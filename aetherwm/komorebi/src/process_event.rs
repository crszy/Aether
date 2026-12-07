use std::process::Command;
use std::sync::Arc;
use std::sync::atomic::Ordering;

use color_eyre::eyre;
use color_eyre::eyre::OptionExt;
use crossbeam_utils::atomic::AtomicConsume;
use parking_lot::Mutex;

use crate::core::OperationDirection;
use crate::core::Rect;
use crate::core::Sizing;
use crate::core::WindowContainerBehaviour;

use crate::CURRENT_VIRTUAL_DESKTOP;
use crate::DefaultLayout;
use crate::FLOATING_APPLICATIONS;
use crate::HIDDEN_HWNDS;
use crate::Layout;
use crate::Notification;
use crate::NotificationEvent;
use crate::REGEX_IDENTIFIERS;
use crate::TRAY_AND_MULTI_WINDOW_IDENTIFIERS;
use crate::VirtualDesktopNotification;
use crate::Window;
use crate::border_manager;
use crate::border_manager::BORDER_OFFSET;
use crate::border_manager::BORDER_WIDTH;
use crate::current_virtual_desktop;
use crate::notify_subscribers;
use crate::splash;
use crate::splash::mdm_enrollment;
use crate::stackbar_manager;
use crate::state::State;
use crate::transparency_manager;
use crate::window::RuleDebug;
use crate::window::should_act;
use crate::window_manager::WindowManager;
use crate::window_manager_event::WindowManagerEvent;
use crate::windows_api::WindowsApi;
use crate::winevent::WinEvent;
use crate::workspace::WorkspaceLayer;

#[tracing::instrument]
pub fn listen_for_events(wm: Arc<Mutex<WindowManager>>) {
    let receiver = wm.lock().incoming_events.clone();

    std::thread::spawn(|| {
        loop {
            if let Ok((mdm, server)) = mdm_enrollment() {
                #[allow(clippy::collapsible_if)]
                if mdm && splash::should().map(|f| f.into()).unwrap_or(true) {
                    let mut args = vec!["splash".to_string()];
                    if let Some(server) = server {
                        if !server.trim().is_empty() {
                            args.push(server);
                        }
                    }

                    let _ = Command::new("aetherwmc").args(&args).spawn();
                }
            }

            std::thread::sleep(std::time::Duration::from_secs(14400));
        }
    });

    std::thread::spawn(move || {
        tracing::info!("listening");
        loop {
            if let Ok(event) = receiver.recv() {
                let mut guard = wm.lock();
                match guard.process_event(event) {
                    Ok(()) => {}
                    Err(error) => {
                        if cfg!(debug_assertions) {
                            tracing::error!("{:?}", error)
                        } else {
                            tracing::error!("{}", error)
                        }
                    }
                }
            }
        }
    });
}

impl WindowManager {
    #[allow(clippy::too_many_lines, clippy::cognitive_complexity)]
    #[tracing::instrument(skip(self, event), fields(event = event.title(), winevent = event.winevent(), hwnd = event.hwnd()))]
    pub fn process_event(&mut self, event: WindowManagerEvent) -> eyre::Result<()> {
        if self.is_paused {
            tracing::trace!("ignoring while paused");
            return Ok(());
        }

        if let WindowManagerEvent::Show(_, window) = event
            && window.closes_at_app_start()
        {
            tracing::info!("closing {} as it opened itself at application start", window.hwnd);
            let _ = window.close();
            return Ok(());
        }

        // Aether: SystemMinimizeEnd arrives while the window still reports as minimized, so should_manage turned
        // it down and a restored window never got its tile back (minimized windows leave the layout). Look again
        // once it is restored.
        if let WindowManagerEvent::Show(WinEvent::SystemMinimizeEnd, window) = event {
            tracing::info!("minimize ended for {}: looking again once it is restored", window.hwnd);
            std::thread::spawn(move || {
                for _ in 0..10 {
                    std::thread::sleep(std::time::Duration::from_millis(100));
                    if !WindowsApi::is_iconic(window.hwnd) {
                        let mut rules = RuleDebug::default();
                        let manage = window.should_manage(None, &mut rules);
                        tracing::info!("{} restored: managing it again ({:?}, {:?})", window.hwnd, manage, rules);
                        let _ = crate::winevent_listener::event_tx()
                            .send(WindowManagerEvent::Manage(window));
                        return;
                    }
                }
            });
        }

        if let WindowManagerEvent::FocusChange(_, window) = event {
            record_foreground(window.hwnd);
        }

        // Aether: a click on a monitor's desktop, its taskbar or a shell surface (bar, launcher) makes that monitor
        // the focused one - also when it has no windows - so the next app opens there, where the user clicked
        if let WindowManagerEvent::FocusChange(_, window) = event
            && clicked_monitor_surface(window)
            && let Some(monitor_idx) = self.monitor_idx_from_current_pos()
            && monitor_idx != self.focused_monitor_idx()
        {
            tracing::info!("focus went to the desktop / shell on monitor {monitor_idx}: it is the focused monitor now");
            self.focus_monitor(monitor_idx)?;
        }

        let mut rule_debug = RuleDebug::default();

        let should_manage = event.window().should_manage(Some(event), &mut rule_debug)?;

        // All event handlers below this point should only be processed if the event is
        // related to a window that should be managed by the WindowManager.
        if !should_manage {
            // Aether: a minimized window no longer passes should_manage, so its minimize event was dropped here
            // (unless transparency was on) and its tile stayed empty: let it through for managed windows
            let mut transparency_override = matches!(event, WindowManagerEvent::Minimize(_, _))
                && self.monitors().iter().any(|m| {
                    m.workspaces()
                        .iter()
                        .any(|w| w.contains_managed_window(event.window().hwnd))
                });

            if transparency_manager::TRANSPARENCY_ENABLED.load_consume() {
                for m in self.monitors() {
                    for w in m.workspaces() {
                        let event_hwnd = event.window().hwnd;

                        let visible_hwnds = w
                            .visible_windows()
                            .iter()
                            .flatten()
                            .map(|w| w.hwnd)
                            .collect::<Vec<_>>();

                        let contains_managed_window = w.contains_managed_window(event_hwnd);

                        // this is for an old stackbar clicking fix
                        if contains_managed_window && !visible_hwnds.contains(&event_hwnd) {
                            transparency_override = true;
                        }

                        // but we always want to handle a minimize event when transparency overrides
                        // are applied
                        if !transparency_override
                            && contains_managed_window
                            && matches!(event, WindowManagerEvent::Minimize(_, _))
                        {
                            transparency_override = true;
                        }
                    }
                }
            }

            if !transparency_override {
                // Aether: a window turned down as it appears (no title / cloaked / still sizing up) gets another look
                // for a few seconds; it used to stay floating until Task View or Alt+Tab focused it (2026-12-07)
                if matches!(
                    event,
                    WindowManagerEvent::Show(WinEvent::ObjectShow, _)
                        | WindowManagerEvent::Uncloak(_, _)
                        | WindowManagerEvent::TitleUpdate(_, _)
                ) && !self.known_hwnds.contains_key(&event.window().hwnd)
                {
                    crate::hypr::recheck_later(event.window(), &rule_debug);
                }
                if rule_debug.matches_ignore_identifier.is_some() {
                    border_manager::send_notification(Option::from(event.hwnd()));
                }

                return Ok(());
            }
        }

        self.rebind_lost_virtual_desktop();
        let mut last_known_virtual_desktop_id = CURRENT_VIRTUAL_DESKTOP.lock();

        if let Some(virtual_desktop_id) = &self.virtual_desktop_id {
            let latest_virtual_desktop_id = current_virtual_desktop();
            if let Some(id) = latest_virtual_desktop_id {
                // if we are on the vd associated with komorebi
                let should_retile = id == *virtual_desktop_id
                    // and we came from a vd not associated with komorebi
                    && (*last_known_virtual_desktop_id).clone().unwrap_or_default() != id;

                *last_known_virtual_desktop_id = Some(id.clone());
                if id != *virtual_desktop_id {
                    tracing::info!(
                        "ignoring events and commands while not on virtual desktop {:?}",
                        virtual_desktop_id
                    );

                    // TODO: when returning from another VD to the VD associated with komorebi
                    // if borders are enabled, they will not be drawn again until the user interacts
                    // with the workspace or forces a retile
                    border_manager::destroy_all_borders()?;

                    // to be consumed by integrating gui applications like bars to know
                    // when to hide visual components which don't make sense when not on
                    // komorebi's associated virtual desktop
                    tracing::debug!(
                        "notifying subscribers that we have left komorebi's associated virtual desktop"
                    );
                    notify_subscribers(
                        Notification {
                            event: NotificationEvent::VirtualDesktop(
                                VirtualDesktopNotification::LeftAssociatedVirtualDesktop,
                            ),
                            state: self.as_ref().into(),
                        },
                        true,
                    )?;

                    return Ok(());
                }

                if should_retile {
                    self.retile_all(true)?;

                    // to be consumed by integrating gui applications like bars to know
                    // when to show visual components associated with komorebi's virtual
                    // desktop
                    tracing::debug!(
                        "notifying subscribers that we are back on komorebi's associated virtual desktop"
                    );
                    notify_subscribers(
                        Notification {
                            event: NotificationEvent::VirtualDesktop(
                                VirtualDesktopNotification::EnteredAssociatedVirtualDesktop,
                            ),
                            state: self.as_ref().into(),
                        },
                        true,
                    )?;
                }
            }
        }

        #[allow(clippy::useless_asref)]
        // We don't have From implemented for &mut WindowManager
        let initial_state = State::from(self.as_ref());

        // Make sure we have the most recently focused monitor from any event
        match event {
            // Aether: only a window the user is already working with moves the focus to its monitor. A NEW window
            // (Show, or the focus it takes on first appearing) shows up wherever its app last put it - usually a
            // monitor that already has windows - and following it made every new app land there instead of on
            // the monitor the user clicked. The new window is placed on the focused monitor instead.
            WindowManagerEvent::FocusChange(_, window) | WindowManagerEvent::Show(_, window)
                if !self.monitors().iter().any(|m| m.workspaces().iter().any(|w| w.contains_window(window.hwnd))) => {}
            WindowManagerEvent::FocusChange(_, window)
            | WindowManagerEvent::Show(_, window)
            | WindowManagerEvent::MoveResizeEnd(_, window) => {
                if let Some(monitor_idx) = self.monitor_idx_from_window(window) {
                    // This is a hidden window apparently associated with COM support mechanisms (based
                    // on a post from http://www.databaseteam.org/1-ms-sql-server/a5bb344836fb889c.htm)
                    //
                    // The hidden window, OLEChannelWnd, associated with this class (spawned by
                    // explorer.exe), after some debugging, is observed to always be tied to the primary
                    // display monitor, or (usually) monitor 0 in the WindowManager state.
                    //
                    // Due to this, at least one user in the Discord has witnessed behaviour where, when
                    // a MonitorPoll event is triggered by OLEChannelWnd, the focused monitor index gets
                    // set repeatedly to 0, regardless of where the current foreground window is actually
                    // located.
                    //
                    // This check ensures that we only update the focused monitor when the window
                    // triggering monitor reconciliation is known to not be tied to a specific monitor.
                    if let Ok(class) = window.class()
                        && class != "OleMainThreadWndClass"
                        && self.focused_monitor_idx() != monitor_idx
                    {
                        self.focus_monitor(monitor_idx)?;
                    }
                }
            }
            _ => {}
        }

        self.enforce_workspace_rules()?;

        if matches!(event, WindowManagerEvent::MouseCapture(..)) {
            tracing::trace!(
                "only reaping orphans and enforcing workspace rules for mouse capture event"
            );
            return Ok(());
        }

        match event {
            WindowManagerEvent::Raise(window) => {
                window.focus(false)?;
                self.has_pending_raise_op = false;
            }
            WindowManagerEvent::Destroy(_, window) | WindowManagerEvent::Unmanage(window) => {
                // Aether: the workspace that holds it on whichever monitor: Windows hands focus to the next window
                // in z-order (often on another monitor) before the destroy arrives, so the focused monitor may
                // already have moved away from the closed window's
                let holder = self.monitors().iter().position(|m| {
                    m.focused_workspace().is_some_and(|w| w.contains_window(window.hwnd))
                });
                if let Some(idx) = holder {
                    if idx == self.focused_monitor_idx() {
                        self.focused_workspace_mut()?.remove_window(window.hwnd)?;
                        self.update_focused_workspace(false, false)?;
                    } else {
                        if let Some(workspace) = self
                            .monitors_mut()
                            .get_mut(idx)
                            .and_then(|m| m.focused_workspace_mut())
                        {
                            workspace.remove_window(window.hwnd)?;
                        }
                        self.update_focused_workspace_by_monitor_idx(idx)?;
                    }

                    self.already_moved_window_handles.lock().remove(&window.hwnd);

                    if matches!(event, WindowManagerEvent::Destroy(..)) && closed_window_had_focus(window.hwnd) {
                        self.focus_after_close(idx)?;
                    }
                }
            }
            WindowManagerEvent::Minimize(_, window) => {
                // During transient display connection changes (e.g. monitor
                // briefly disconnecting and reconnecting), Windows may fire
                // SystemMinimizeStart for windows on the affected monitor.
                // We must not treat these OS-initiated minimizes as user
                // actions, otherwise the window gets removed from the
                // workspace and the reconciliator cannot restore it.
                if crate::monitor_reconciliator::display_change_in_progress(
                    std::time::Duration::from_secs(10),
                ) {
                    tracing::debug!(
                        "ignoring minimize during display connection change for hwnd: {}",
                        window.hwnd
                    );
                } else {
                    let mut hide = false;

                    {
                        let programmatically_hidden_hwnds = HIDDEN_HWNDS.lock();
                        if !programmatically_hidden_hwnds.contains(&window.hwnd) {
                            hide = true;
                        }
                    }

                    if hide {
                        // Aether: the workspace that holds it, on whichever monitor (not only the focused one)
                        let holder = self.monitors().iter().position(|m| {
                            m.focused_workspace()
                                .is_some_and(|w| w.contains_managed_window(window.hwnd))
                        });
                        let focused_idx = self.focused_monitor_idx();
                        match holder {
                            Some(idx) if idx != focused_idx => {
                                if let Some(workspace) = self
                                    .monitors_mut()
                                    .get_mut(idx)
                                    .and_then(|m| m.focused_workspace_mut())
                                {
                                    workspace.remove_window(window.hwnd)?;
                                }
                                self.update_focused_workspace_by_monitor_idx(idx)?;
                            }
                            Some(_) => {
                                self.focused_workspace_mut()?.remove_window(window.hwnd)?;
                                self.update_focused_workspace(false, false)?;
                            }
                            None => {}
                        }
                    }
                }
            }
            WindowManagerEvent::Hide(_, window) => {
                let mut hide = false;
                // Some major applications unfortunately send the HIDE signal when they are being
                // minimized or destroyed. Applications that close to the tray also do the same,
                // and will have is_window() return true, as the process is still running even if
                // the window is not visible.
                {
                    let tray_and_multi_window_identifiers =
                        TRAY_AND_MULTI_WINDOW_IDENTIFIERS.lock();
                    let regex_identifiers = REGEX_IDENTIFIERS.lock();

                    let title = &window.title()?;
                    let exe_name = &window.exe()?;
                    let class = &window.class()?;
                    let path = &window.path()?;

                    // We don't want to purge windows that have been deliberately hidden by us, eg. when
                    // they are not on the top of a container stack.
                    let programmatically_hidden_hwnds = HIDDEN_HWNDS.lock();
                    let should_act = should_act(
                        title,
                        exe_name,
                        class,
                        path,
                        &tray_and_multi_window_identifiers,
                        &regex_identifiers,
                    )
                    .is_some();

                    if !window.is_window()
                        || (should_act && !programmatically_hidden_hwnds.contains(&window.hwnd))
                    {
                        hide = true;
                    }
                }

                if hide {
                    self.focused_workspace_mut()?.remove_window(window.hwnd)?;
                    self.update_focused_workspace(false, false)?;
                }

                let mut already_moved_window_handles = self.already_moved_window_handles.lock();

                already_moved_window_handles.remove(&window.hwnd);
            }
            WindowManagerEvent::FocusChange(_, window) => {
                // Hyprland mode: a focused window komorebi does not hold anywhere gets tiled (hypr::adopt_unmanaged)
                if crate::hypr::adopt_unmanaged(self, window) {
                    return Ok(());
                }
                // don't want to trigger the full workspace updates when there are no managed
                // containers - this makes floating windows on empty workspaces go into very
                // annoying focus change loops which prevents users from interacting with them
                if !matches!(
                    self.focused_workspace()?.layout,
                    Layout::Default(DefaultLayout::Scrolling)
                ) && !self.focused_workspace()?.containers().is_empty()
                {
                    self.update_focused_workspace(self.mouse_follows_focus, false)?;
                }

                let workspace = self.focused_workspace_mut()?;
                let floating_window_idx = workspace
                    .floating_windows()
                    .iter()
                    .position(|w| w.hwnd == window.hwnd);

                match floating_window_idx {
                    None => {
                        if let Some(w) = &workspace.maximized_window
                            && w.hwnd == window.hwnd
                        {
                            return Ok(());
                        }

                        if let Some(monocle) = &workspace.monocle_container {
                            if let Some(window) = monocle.focused_window() {
                                window.focus(false)?;
                            }
                        } else {
                            workspace.focus_container_by_window(window.hwnd)?;
                        }

                        workspace.layer = WorkspaceLayer::Tiling;

                        if matches!(
                            self.focused_workspace()?.layout,
                            Layout::Default(DefaultLayout::Scrolling)
                        ) && !self.focused_workspace()?.containers().is_empty()
                        {
                            self.update_focused_workspace(self.mouse_follows_focus, false)?;
                        }
                    }
                    Some(idx) => {
                        if let Some(_window) = workspace.floating_windows().get(idx) {
                            workspace.layer = WorkspaceLayer::Floating;
                        }
                    }
                }
            }
            WindowManagerEvent::Show(_, window)
            | WindowManagerEvent::Manage(window)
            | WindowManagerEvent::Uncloak(_, window) => {
                if matches!(event, WindowManagerEvent::Uncloak(_, _))
                    && self.uncloack_to_ignore >= 1
                {
                    tracing::info!("ignoring uncloak after monocle move by mouse across monitors");
                    self.uncloack_to_ignore = self.uncloack_to_ignore.saturating_sub(1);
                } else {
                    // Aether: a window opening for the first time goes to the monitor under the mouse,
                    // as on Hyprland; it went to whichever monitor the WM last had focused, so an app
                    // started on one screen opened on the other (2026-12-07).
                    if !matches!(event, WindowManagerEvent::Uncloak(_, _))
                        && !self.known_hwnds.contains_key(&window.hwnd)
                        && let Some(cursor_idx) = self.monitor_idx_from_current_pos()
                        && cursor_idx != self.focused_monitor_idx()
                    {
                        self.focus_monitor(cursor_idx)?;
                    }

                    let focused_monitor_idx = self.focused_monitor_idx();
                    let focused_workspace_idx =
                        self.focused_workspace_idx_for_monitor_idx(focused_monitor_idx)?;

                    let mut needs_reconciliation = None;

                    // There are some applications such as Firefox where, if they are focused when a
                    // workspace switch takes place, it will fire an additional Show event, which will
                    // result in them being associated with both the original workspace and the workspace
                    // being switched to. This loop is to try to ensure that we don't end up with
                    // duplicates across multiple workspaces, as it results in ghost layout tiles.
                    let mut proceed = true;

                    // Check for potential `alt-tab` event
                    if matches!(
                        event,
                        WindowManagerEvent::Uncloak(_, _) | WindowManagerEvent::Show(_, _)
                    ) {
                        needs_reconciliation = self.needs_reconciliation(window)?;

                        if needs_reconciliation.is_some()
                            && matches!(event, WindowManagerEvent::Uncloak(_, _))
                            && crate::window_manager::workspace_focused_recently()
                        {
                            tracing::info!(
                                "ignoring uncloak of a window on another workspace right after a workspace switch"
                            );
                            window.hide();
                            if let Ok(focused) = self.focused_window() {
                                focused.focus(false)?;
                            }
                            needs_reconciliation = None;
                            proceed = false;
                        } else if let Some((m_idx, ws_idx)) = needs_reconciliation {
                            self.perform_reconciliation(window, (m_idx, ws_idx))?;

                            // Since there was a reconciliation after an `alt-tab`, that means this
                            // window is already handled by komorebi so we shouldn't proceed with
                            // adding it as a new window.
                            proceed = false;
                        }
                    }

                    // Aether: a window komorebi has never seen grows in (windowsIn) on its first placement
                    if proceed
                        && !matches!(event, WindowManagerEvent::Uncloak(_, _))
                        && !self.known_hwnds.contains_key(&window.hwnd)
                    {
                        crate::animation::workspace::note_new_window(window.hwnd);
                    }

                    if let Some((m_idx, w_idx)) = self.known_hwnds.get(&window.hwnd)
                        && let Some(focused_workspace_idx) = self
                            .monitors()
                            .get(*m_idx)
                            .map(|m| m.focused_workspace_idx())
                        && *m_idx != self.focused_monitor_idx()
                        && *w_idx != focused_workspace_idx
                    {
                        tracing::debug!(
                            "ignoring show event for window already associated with another workspace"
                        );

                        window.hide();
                        proceed = false;
                    }

                    // after enforce_workspace_rules() has run, check if window exists in ANY workspace
                    // to prevent duplication when workspace rules move windows across workspaces
                    if proceed {
                        let window_already_managed = self
                            .monitors()
                            .iter()
                            .flat_map(|m| m.workspaces())
                            .any(|ws| ws.contains_window(window.hwnd));

                        if window_already_managed {
                            tracing::debug!(
                                "skipping window addition, already managed after workspace rule enforcement"
                            );

                            proceed = false;
                        }
                    }

                    if proceed {
                        let behaviour = self.window_management_behaviour(
                            focused_monitor_idx,
                            focused_workspace_idx,
                        );
                        let workspace = self.focused_workspace_mut()?;
                        let workspace_contains_window = workspace.contains_window(window.hwnd);
                        let monocle_container = workspace.monocle_container.clone();

                        if !workspace_contains_window && needs_reconciliation.is_none() {
                            let floating_applications = FLOATING_APPLICATIONS.lock();
                            let mut should_float = false;

                            if !floating_applications.is_empty() {
                                let regex_identifiers = REGEX_IDENTIFIERS.lock();

                                if let (Ok(title), Ok(exe_name), Ok(class), Ok(path)) =
                                    (window.title(), window.exe(), window.class(), window.path())
                                {
                                    should_float = should_act(
                                        &title,
                                        &exe_name,
                                        &class,
                                        &path,
                                        &floating_applications,
                                        &regex_identifiers,
                                    )
                                    .is_some();
                                }
                            }

                            if behaviour.float_override
                                || behaviour.floating_layer_override
                                || (should_float && !matches!(event, WindowManagerEvent::Manage(_)))
                            {
                                let placement = if behaviour.floating_layer_override {
                                    // Floating layer override placement
                                    behaviour.floating_layer_placement
                                } else if behaviour.float_override {
                                    // Float override placement
                                    behaviour.float_override_placement
                                } else {
                                    // Float rule placement
                                    behaviour.float_rule_placement
                                };
                                // Center floating windows according to the proper placement if not
                                // on a floating workspace
                                let center_spawned_floats =
                                    placement.should_center() && workspace.tile;
                                workspace.floating_windows_mut().push_back(window);
                                workspace.layer = WorkspaceLayer::Floating;
                                if center_spawned_floats {
                                    let mut floating_window = window;
                                    floating_window.center(
                                        &workspace.globals.work_area,
                                        placement.should_resize(),
                                    )?;
                                }
                                self.update_focused_workspace(false, false)?;
                            } else {
                                match behaviour.current_behaviour {
                                    WindowContainerBehaviour::Create => {
                                        workspace.new_container_for_window(window);
                                        workspace.layer = WorkspaceLayer::Tiling;
                                        self.update_focused_workspace(false, false)?;
                                    }
                                    WindowContainerBehaviour::Append => {
                                        workspace
                                            .focused_container_mut()
                                            .ok_or_eyre("there is no focused container")?
                                            .add_window(window);
                                        workspace.layer = WorkspaceLayer::Tiling;
                                        self.update_focused_workspace(true, false)?;
                                        stackbar_manager::send_notification();
                                    }
                                }
                            }

                            if (self.focused_workspace()?.containers().len() == 1
                                && self.focused_workspace()?.floating_windows().is_empty())
                                || (self.focused_workspace()?.containers().is_empty()
                                    && self.focused_workspace()?.floating_windows().len() == 1)
                            {
                                // If after adding this window the workspace only contains 1 window, it
                                // means it was previously empty and we focused the desktop to unfocus
                                // any previous window from other workspace, so now we need to focus
                                // this window again. This is needed because sometimes some windows
                                // first send the `FocusChange` event and only the `Show` event after
                                // and we will be focusing the desktop on the `FocusChange` event since
                                // it is still empty.
                                window.focus(self.mouse_follows_focus)?;
                            }
                        }

                        if workspace_contains_window {
                            let mut monocle_window_event = false;
                            if let Some(ref monocle) = monocle_container
                                && let Some(monocle_window) = monocle.focused_window()
                                && monocle_window.hwnd == window.hwnd
                            {
                                monocle_window_event = true;
                            }

                            let workspace = self.focused_workspace()?;
                            if !(monocle_window_event || workspace.layer != WorkspaceLayer::Tiling)
                                && monocle_container.is_some()
                            {
                                window.hide();
                            }
                        }
                    }
                }
            }
            WindowManagerEvent::MoveResizeStart(_, window) => {
                let monitor_idx = self.focused_monitor_idx();
                let workspace_idx = self
                    .focused_monitor()
                    .ok_or_eyre("there is no monitor with this idx")?
                    .focused_workspace_idx();

                WindowsApi::bring_window_to_top(window.hwnd)?;

                let pending_move_op = Arc::make_mut(&mut self.pending_move_op);
                *pending_move_op = Option::from((monitor_idx, workspace_idx, window.hwnd));
            }
            WindowManagerEvent::MoveResizeEnd(_, window) => {
                // We need this because if the event ends on a different monitor,
                // that monitor will already have been focused and updated in the state
                let pending = *self.pending_move_op;
                // Always consume the pending move op whenever this event is handled
                let pending_move_op = Arc::make_mut(&mut self.pending_move_op);
                *pending_move_op = None;

                // If the window handles don't match then something went wrong and the pending move
                // is not related to this current move, if so abort this operation.
                if let Some((_, _, w_hwnd)) = pending
                    && w_hwnd != window.hwnd
                {
                    color_eyre::eyre::bail!(
                        "window handles for move operation don't match: {} != {}",
                        w_hwnd,
                        window.hwnd
                    );
                }

                let target_monitor_idx = self
                    .monitor_idx_from_current_pos()
                    .ok_or_eyre("cannot get monitor idx from current position")?;

                let focused_monitor_idx = self.focused_monitor_idx();
                let focused_workspace_idx = self.focused_workspace_idx().unwrap_or_default();
                let window_management_behaviour =
                    self.window_management_behaviour(focused_monitor_idx, focused_workspace_idx);

                let workspace = self.focused_workspace_mut()?;
                let focused_container_idx = workspace.focused_container_idx();
                let new_position = WindowsApi::window_rect(window.hwnd)?;
                let old_position = *workspace
                    .latest_layout
                    .get(focused_container_idx)
                    // If the move was to another monitor with an empty workspace, the
                    // workspace here will refer to that empty workspace, which won't
                    // have any latest layout set. We fall back to a Default for Rect
                    // which allows us to make a reasonable guess that the drag has taken
                    // place across a monitor boundary to an empty workspace
                    .unwrap_or(&Rect::default());

                // This will be true if we have moved to another monitor
                let mut moved_across_monitors = false;

                if let Some((m_idx, _)) = self.known_hwnds.get(&window.hwnd)
                    && *m_idx != target_monitor_idx
                {
                    moved_across_monitors = true;
                }

                if let Some((origin_monitor_idx, origin_workspace_idx, _)) = pending {
                    // If we didn't move to another monitor with an empty workspace, it is
                    // still possible that we moved to another monitor with a populated workspace
                    if !moved_across_monitors {
                        // So we'll check if the origin monitor index and the target monitor index
                        // are different, if they are, we can set the override
                        moved_across_monitors = origin_monitor_idx != target_monitor_idx;

                        if moved_across_monitors {
                            // Want to make sure that we exclude unmanaged windows from cross-monitor
                            // moves with a mouse, otherwise the currently focused idx container will
                            // be moved when we just want to drag an unmanaged window
                            let origin_workspace = self
                                .monitors()
                                .get(origin_monitor_idx)
                                .ok_or_eyre("cannot get monitor idx")?
                                .workspaces()
                                .get(origin_workspace_idx)
                                .ok_or_eyre("cannot get workspace idx")?;

                            let managed_window = origin_workspace.contains_window(window.hwnd);

                            if !managed_window {
                                moved_across_monitors = false;
                            }
                        }
                    }
                }

                let workspace = self.focused_workspace_mut()?;
                if (workspace.tile && workspace.contains_managed_window(window.hwnd))
                    || moved_across_monitors
                {
                    let resize = Rect {
                        left: new_position.left - old_position.left,
                        top: new_position.top - old_position.top,
                        right: new_position.right - old_position.right,
                        bottom: new_position.bottom - old_position.bottom,
                    };

                    // If we have moved across the monitors, use that override, otherwise determine
                    // if a move has taken place by ruling out a resize
                    let right_bottom_constant = 0;

                    let is_move = moved_across_monitors
                        || resize.right.abs() == right_bottom_constant
                            && resize.bottom.abs() == right_bottom_constant;

                    if is_move {
                        tracing::info!("moving with mouse");

                        if moved_across_monitors {
                            if let Some((origin_monitor_idx, origin_workspace_idx, w_hwnd)) =
                                pending
                            {
                                let target_workspace_idx = self
                                    .monitors()
                                    .get(target_monitor_idx)
                                    .ok_or_eyre("there is no monitor at this idx")?
                                    .focused_workspace_idx();

                                let target_container_idx = self
                                    .monitors()
                                    .get(target_monitor_idx)
                                    .ok_or_eyre("there is no monitor at this idx")?
                                    .focused_workspace()
                                    .ok_or_eyre("there is no focused workspace for this monitor")?
                                    .container_idx_from_current_point()
                                    // Default to 0 in the case of an empty workspace
                                    .unwrap_or(0);

                                let origin = (origin_monitor_idx, origin_workspace_idx, w_hwnd);
                                let target = (
                                    target_monitor_idx,
                                    target_workspace_idx,
                                    target_container_idx,
                                );
                                self.transfer_window(origin, target)?;

                                // We want to make sure both the origin and target monitors are updated,
                                // so that we don't have ghost tiles until we force an interaction on
                                // the origin monitor's focused workspace
                                self.focus_monitor(origin_monitor_idx)?;
                                let origin_monitor = self
                                    .monitors_mut()
                                    .get_mut(origin_monitor_idx)
                                    .ok_or_eyre("there is no monitor at this idx")?;
                                origin_monitor.focus_workspace(origin_workspace_idx)?;
                                self.update_focused_workspace(false, false)?;

                                self.focus_monitor(target_monitor_idx)?;
                                let target_monitor = self
                                    .monitors_mut()
                                    .get_mut(target_monitor_idx)
                                    .ok_or_eyre("there is no monitor at this idx")?;
                                target_monitor.focus_workspace(target_workspace_idx)?;
                                self.update_focused_workspace(false, false)?;

                                // Make sure to give focus to the moved window again
                                window.focus(self.mouse_follows_focus)?;
                            }
                        } else if window_management_behaviour.float_override {
                            workspace.floating_windows_mut().push_back(window);
                            self.update_focused_workspace(false, false)?;
                        } else {
                            match window_management_behaviour.current_behaviour {
                                WindowContainerBehaviour::Create => {
                                    match workspace.container_idx_from_current_point() {
                                        Some(target_idx) => {
                                            workspace
                                                .swap_containers(focused_container_idx, target_idx);
                                            self.update_focused_workspace(false, false)?;
                                        }
                                        None => {
                                            self.update_focused_workspace(
                                                self.mouse_follows_focus,
                                                false,
                                            )?;
                                        }
                                    }
                                }
                                WindowContainerBehaviour::Append => {
                                    match workspace.container_idx_from_current_point() {
                                        Some(target_idx) => {
                                            workspace.move_window_to_container(target_idx)?;
                                            self.update_focused_workspace(false, false)?;
                                        }
                                        None => {
                                            self.update_focused_workspace(
                                                self.mouse_follows_focus,
                                                false,
                                            )?;
                                        }
                                    }

                                    stackbar_manager::send_notification();
                                }
                            }
                        }
                    } else {
                        tracing::info!("resizing with mouse");
                        let mut ops = vec![];

                        macro_rules! resize_op {
                            ($coordinate:expr, $comparator:tt, $direction:expr) => {{
                                let adjusted = $coordinate * 2;
                                let sizing = if adjusted $comparator 0 {
                                    Sizing::Decrease
                                } else {
                                    Sizing::Increase
                                };

                                ($direction, sizing, adjusted.abs())
                            }};
                        }

                        if resize.left != 0 {
                            ops.push(resize_op!(resize.left, >, OperationDirection::Left));
                        }

                        if resize.top != 0 {
                            ops.push(resize_op!(resize.top, >, OperationDirection::Up));
                        }

                        // TODO: Determine if this is still needed
                        let top_left_constant = BORDER_WIDTH.load(Ordering::SeqCst)
                            + BORDER_OFFSET.load(Ordering::SeqCst);

                        if resize.right != 0
                            && (resize.left == top_left_constant || resize.left == 0)
                        {
                            ops.push(resize_op!(resize.right, <, OperationDirection::Right));
                        }

                        if resize.bottom != 0
                            && (resize.top == top_left_constant || resize.top == 0)
                        {
                            ops.push(resize_op!(resize.bottom, <, OperationDirection::Down));
                        }

                        for (edge, sizing, delta) in ops {
                            self.resize_window(edge, sizing, delta, true)?;
                        }

                        self.update_focused_workspace(false, false)?;
                    }
                }
            }
            // Aether: a window that got its title after it appeared qualifies now - tile it (2026-12-07)
            WindowManagerEvent::TitleUpdate(_, window) => {
                crate::hypr::adopt_unmanaged(self, window);
            }
            WindowManagerEvent::MouseCapture(..) | WindowManagerEvent::Cloak(..) => {}
        };

        // If we unmanaged a window, it shouldn't be immediately hidden behind managed windows
        if let WindowManagerEvent::Unmanage(mut window) = event {
            window.center(&self.focused_monitor_work_area()?, true)?;
        }

        self.tidy_dynamic_workspaces();

        // Update list of known_hwnds and their monitor/workspace index pair
        self.update_known_hwnds();

        notify_subscribers(
            Notification {
                event: NotificationEvent::WindowManager(event),
                state: self.as_ref().into(),
            },
            initial_state.has_been_modified(self.as_ref()),
        )?;

        border_manager::send_notification(Some(event.hwnd()));
        transparency_manager::send_notification();
        stackbar_manager::send_notification();

        // Too many spammy OBJECT_NAMECHANGE events from JetBrains IDEs
        if !matches!(
            event,
            WindowManagerEvent::Show(WinEvent::ObjectNameChange, _)
        ) {
            tracing::info!("processed: {}", event.window().to_string());
        } else {
            tracing::trace!("processed: {}", event.window().to_string());
        }

        Ok(())
    }

    /// Checks if this window is from another unfocused workspace or is an unfocused window on a
    /// stack container. If it is it will return the monitor/workspace index pair of this window so
    /// that a reconciliation of that monitor/workspace can be done.
    fn needs_reconciliation(&self, window: Window) -> color_eyre::Result<Option<(usize, usize)>> {
        let focused_monitor_idx = self.focused_monitor_idx();
        let focused_workspace_idx =
            self.focused_workspace_idx_for_monitor_idx(focused_monitor_idx)?;

        let focused_pair = (focused_monitor_idx, focused_workspace_idx);

        let mut needs_reconciliation = None;

        if let Some((m_idx, ws_idx)) = self.known_hwnds.get(&window.hwnd) {
            if (*m_idx, *ws_idx) == focused_pair {
                if let Some(target_workspace) = self
                    .monitors()
                    .get(*m_idx)
                    .and_then(|m| m.workspaces().get(*ws_idx))
                {
                    if let Some(monocle_with_window) = target_workspace
                        .monocle_container
                        .as_ref()
                        .and_then(|m| m.contains_window(window.hwnd).then_some(m))
                    {
                        if monocle_with_window.focused_window() != Some(&window) {
                            tracing::debug!("Needs reconciliation within a monocled stack");
                            needs_reconciliation = Some((*m_idx, *ws_idx));
                        }
                    } else {
                        let c_idx = target_workspace.container_idx_for_window(window.hwnd);

                        if let Some(target_container) =
                            c_idx.and_then(|c_idx| target_workspace.containers().get(c_idx))
                            && target_container.focused_window() != Some(&window)
                        {
                            tracing::debug!(
                                "Needs reconciliation within a stack on the focused workspace"
                            );
                            needs_reconciliation = Some((*m_idx, *ws_idx));
                        }
                    }
                }
            } else {
                tracing::debug!("Needs reconciliation for a different monitor/workspace pair");
                needs_reconciliation = Some((*m_idx, *ws_idx));
            }
        }

        Ok(needs_reconciliation)
    }

    /// When there was an `alt-tab` to a hidden window we need to perform a reconciliation, meaning
    /// we need to update the focused monitor, workspace, container and window indices to the ones
    /// corresponding to the window the user just alt-tabbed into.
    fn perform_reconciliation(
        &mut self,
        window: Window,
        reconciliation_pair: (usize, usize),
    ) -> color_eyre::Result<()> {
        let (m_idx, ws_idx) = reconciliation_pair;

        tracing::debug!("performing reconciliation");
        self.focus_monitor(m_idx)?;
        let mouse_follows_focus = self.mouse_follows_focus;
        let offset = self.work_area_offset;

        if let Some(monitor) = self.focused_monitor_mut() {
            if ws_idx != monitor.focused_workspace_idx() {
                let previous_idx = monitor.focused_workspace_idx();
                monitor.last_focused_workspace = Option::from(previous_idx);
                monitor.focus_workspace(ws_idx)?;
            }
            if let Some(workspace) = monitor.focused_workspace_mut() {
                let mut layer = WorkspaceLayer::Tiling;
                if let Some((monocle, idx)) = workspace
                    .monocle_container
                    .as_mut()
                    .and_then(|m| m.idx_for_window(window.hwnd).map(|i| (m, i)))
                {
                    monocle.focus_window(idx);
                } else if workspace
                    .floating_windows()
                    .iter()
                    .any(|w| w.hwnd == window.hwnd)
                {
                    layer = WorkspaceLayer::Floating;
                } else if workspace
                    .maximized_window
                    .is_none_or(|w| w.hwnd != window.hwnd)
                {
                    // If the window is the maximized window do nothing, else we
                    // reintegrate the monocle if it exists and then focus the
                    // container
                    if workspace.monocle_container.is_some() {
                        tracing::info!("disabling monocle");
                        for container in workspace.containers_mut() {
                            container.restore();
                        }
                        for window in workspace.floating_windows_mut() {
                            window.restore();
                        }
                        workspace.reintegrate_monocle_container()?;
                    }
                    workspace.focus_container_by_window(window.hwnd)?;
                }
                workspace.layer = layer;
            }
            monitor.load_focused_workspace(mouse_follows_focus)?;
            monitor.update_focused_workspace(offset)?;
        }

        Ok(())
    }
}

/// Aether: the desktop, a taskbar or one of the shell's own windows (qsw / qs) - what the user clicks on a monitor
/// that has no app windows
fn clicked_monitor_surface(window: Window) -> bool {
    if let Ok(class) = window.class()
        && matches!(class.as_str(), "Progman" | "WorkerW" | "Shell_TrayWnd" | "Shell_SecondaryTrayWnd")
    {
        return true;
    }
    window.exe().is_ok_and(|exe| {
        // up to the first dot: a running exe renamed for a backup reports the new name ("qsw.exe.before-x")
        let stem = exe.split('.').next().unwrap_or_default().to_ascii_lowercase();
        stem == "qsw" || stem == "qs"
    })
}

/// the last two foreground windows and when the newer one came: after an Alt+F4 Windows activates the next window
/// in z-order (often on the other monitor) before the destroy event arrives
static FOREGROUND_TRAIL: Mutex<(isize, isize, Option<std::time::Instant>)> = Mutex::new((0, 0, None));

fn record_foreground(hwnd: isize) {
    let mut trail = FOREGROUND_TRAIL.lock();
    if trail.0 != hwnd {
        *trail = (hwnd, trail.0, Some(std::time::Instant::now()));
    }
}

/// the closed window was the one the user was in: still the foreground one, or it was until Windows handed focus on
/// a moment ago. A window closing in the background (a popup, a game launcher) must not move focus
fn closed_window_had_focus(hwnd: isize) -> bool {
    let trail = FOREGROUND_TRAIL.lock();
    trail.0 == hwnd
        || (trail.1 == hwnd && trail.2.is_some_and(|t| t.elapsed() < std::time::Duration::from_millis(750)))
}

impl WindowManager {
    /// Hyprland: after a close focus goes to the window under the cursor, else to the last focused window of the
    /// workspace under the cursor - not to whatever Windows picked next in z-order on another monitor
    fn focus_after_close(&mut self, closed_on: usize) -> eyre::Result<()> {
        let target = self.monitor_idx_from_current_pos().unwrap_or(closed_on);
        let under_cursor = WindowsApi::cursor_pos()
            .map(crate::hypr::binds::root_window_at)
            .unwrap_or_default();
        let Some(workspace) = self.monitors().get(target).and_then(|m| m.focused_workspace()) else {
            return Ok(());
        };
        let candidate = if under_cursor != 0 && workspace.contains_window(under_cursor) {
            Some(under_cursor)
        } else {
            workspace
                .focused_container()
                .and_then(|c| c.focused_window())
                .map(|w| w.hwnd)
        };

        if target != self.focused_monitor_idx() {
            self.focus_monitor(target)?;
        }
        let Some(hwnd) = candidate else {
            tracing::info!("focus after close: monitor {target} has no window to focus");
            return Ok(());
        };
        if WindowsApi::foreground_window().is_ok_and(|fg| fg == hwnd) {
            return Ok(());
        }
        if let Some(workspace) = self.monitors_mut().get_mut(target).and_then(|m| m.focused_workspace_mut()) {
            let _ = workspace.focus_container_by_window(hwnd);
        }
        tracing::info!("focus after close: {hwnd} on monitor {target} (under the cursor or last focused there)");
        Window::from(hwnd).focus(false)
    }
}
