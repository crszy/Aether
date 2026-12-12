package main

import (
	"context"
	"log"
	"os"
	"time"
)

// aetherPollPalette is the Windows stand-in for the inotify watch: there is no inotify, so the file's size and
// modification time are checked once a second and reload runs on every change (written, replaced, removed).
// One read at the start covers a write that landed between main's first read and the first check.
func aetherPollPalette(ctx context.Context, path string, reload func() error) error {
	state := func() (time.Time, int64, bool) {
		fi, err := os.Stat(path)
		if err != nil {
			return time.Time{}, 0, false
		}
		return fi.ModTime(), fi.Size(), true
	}
	read := func() {
		if err := reload(); err != nil {
			log.Printf("palette update ignored: %v", err)
		}
	}
	mod, size, ok := state()
	if ok {
		read()
	}
	tick := time.NewTicker(time.Second)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-tick.C:
		}
		m, s, o := state()
		if m.Equal(mod) && s == size && o == ok {
			continue
		}
		mod, size, ok = m, s, o
		read()
	}
}
