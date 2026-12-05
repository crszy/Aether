#include "password_check.hpp"

#include <string>
#include <thread>

#include <algorithm>

#include <qcryptographichash.h>
#include <qmetaobject.h>
#include <qpassworddigestor.h>
#include <qpointer.h>
#include <qrandom.h>
#include <qt_windows.h>
#define SECURITY_WIN32
#include <security.h>

namespace qs::windows::sys {

namespace {

std::wstring samName() {
	wchar_t buf[512];
	ULONG len = 512;
	if (GetUserNameExW(NameSamCompatible, buf, &len)) return std::wstring(buf, len);
	DWORD n = 512;
	if (GetUserNameW(buf, &n)) return std::wstring(L".\\") + buf;
	return {};
}

} // namespace

QString PasswordCheck::userName() { return QString::fromStdWString(samName()); }

QString PasswordCheck::newSalt() {
	QByteArray salt(16, Qt::Uninitialized);
	QRandomGenerator::system()->fillRange(reinterpret_cast<quint32*>(salt.data()), salt.size() / 4);
	return QString::fromLatin1(salt.toHex());
}

QString PasswordCheck::hashPin(const QString& pin, const QString& saltHex) {
	auto key = QPasswordDigestor::deriveKeyPbkdf2(
	    QCryptographicHash::Sha256, pin.toUtf8(), QByteArray::fromHex(saltHex.toLatin1()), 100000, 32
	);
	return QString::fromLatin1(key.toHex());
}

// Either password unlocks: the Aether password (when one is set) or the Windows account's password.
// So an account with no Windows password can still be locked with an Aether password, and once an
// Aether password is set an empty box no longer unlocks. Nothing is stored or logged: the text is wiped
// as soon as it has been checked.
void PasswordCheck::verify(const QString& password) {
	auto sam = samName();
	auto slash = sam.find(L'\\');
	std::wstring domain = slash == std::wstring::npos ? L"." : sam.substr(0, slash);
	std::wstring user = slash == std::wstring::npos ? sam : sam.substr(slash + 1);

	QPointer<PasswordCheck> self(this);
	std::thread([self,
	             user = std::move(user),
	             domain = std::move(domain),
	             text = password,
	             salt = this->mPinSalt,
	             want = this->mPinHash]() mutable {
		const bool hasPin = !want.isEmpty();
		bool ok = false;

		// 1. the Aether password (PBKDF2 is deliberately slow, hence the thread), constant-time compare
		if (hasPin) {
			auto got = hashPin(text, salt).toLatin1();
			auto expect = want.toLower().toLatin1();
			unsigned diff = got.size() == expect.size() ? 0u : 1u;
			for (qsizetype i = 0; i < std::min(got.size(), expect.size()); ++i) diff |= unsigned(got[i] ^ expect[i]);
			ok = diff == 0;
		}

		// 2. the Windows password
		DWORD err = 0;
		if (!ok) {
			auto pw = text.toStdWString();
			const bool blank = pw.empty();
			HANDLE token = nullptr;
			ok = LogonUserW(user.c_str(), domain.c_str(), pw.c_str(), LOGON32_LOGON_INTERACTIVE, LOGON32_PROVIDER_DEFAULT, &token);
			err = ok ? 0 : GetLastError();
			if (token != nullptr) CloseHandle(token);
			SecureZeroMemory(pw.data(), pw.size() * sizeof(wchar_t));
			// an account without a Windows password: Windows refuses blank logons with ERROR_ACCOUNT_RESTRICTION.
			// That only unlocks when there is no Aether password either.
			if (!ok && blank && err == ERROR_ACCOUNT_RESTRICTION && !hasPin) ok = true;
		}
		text.fill(QChar(0));

		QString message;
		if (!ok) {
			switch (err) {
			case ERROR_ACCOUNT_LOCKED_OUT: message = QStringLiteral("The account is locked out"); break;
			case 0:
			case ERROR_LOGON_FAILURE:
			case ERROR_ACCOUNT_RESTRICTION: message = QStringLiteral("Wrong password"); break;
			default: message = QStringLiteral("Windows could not check the password (error %1)").arg(err);
			}
		}
		if (self) {
			QMetaObject::invokeMethod(self.data(), [self, ok, message] {
				if (self) emit self->finished(ok, message);
			}, Qt::QueuedConnection);
		}
	}).detach();
}

} // namespace qs::windows::sys
