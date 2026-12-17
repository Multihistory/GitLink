/*
 *  gitLink
 *
 *  Created by John Fultz on 6/18/14.
 *  Copyright (c) 2014 Wolfram Research. All rights reserved.
 *
 */

#include <string>
#include <cstdio>
#include <cstring>
#include <sys/types.h>
#include <sys/stat.h>
#include "mathlink.h"
#include "RemoteConnector.h"
#include "WolframLibrary.h"
#include "MLHelper.h"
#include "PathString.h"
#include "git2/sys/errors.h"

#if WIN
#include <windows.h>
#endif

#if WIN
static std::wstring WideFromUTF8(const std::string& str)
{
	int len = MultiByteToWideChar(CP_UTF8, 0, str.c_str(), -1, NULL, 0);
	if (len <= 0)
		return std::wstring();
	std::wstring wide(len, L'\0');
	MultiByteToWideChar(CP_UTF8, 0, str.c_str(), -1, &wide[0], len);
	wide.resize(len - 1);
	return wide;
}

/// Converts to the ANSI code page, unless that would lose characters.
static bool AnsiFromWide(const std::wstring& wide, std::string& ansi)
{
	if (wide.empty())
		return false;
	BOOL usedDefaultChar = FALSE;
	int len = WideCharToMultiByte(CP_ACP, WC_NO_BEST_FIT_CHARS, wide.c_str(), -1, NULL, 0, NULL, &usedDefaultChar);
	if (len <= 0 || usedDefaultChar)
		return false;
	ansi.assign(len, '\0');
	WideCharToMultiByte(CP_ACP, WC_NO_BEST_FIT_CHARS, wide.c_str(), -1, &ansi[0], len, NULL, NULL);
	ansi.resize(len - 1);
	return true;
}

/// libssh2 opens key files with fopen, which takes file names in the ANSI code page, not in UTF-8.
/// Returns the name to give it, or an empty string if there is none.
static std::string KeyFileNameForLibssh2(const std::string& utf8Path)
{
	bool ascii = true;
	for (unsigned char c : utf8Path)
		ascii = ascii && c < 0x80;
	if (ascii || GetACP() == CP_UTF8)
		return utf8Path;

	std::wstring wide = WideFromUTF8(utf8Path);
	std::string ansi;
	if (AnsiFromWide(wide, ansi))
		return ansi;

	// The 8.3 short name, if the volume has them, is ASCII.
	DWORD len = GetShortPathNameW(wide.c_str(), NULL, 0);
	if (len > 0)
	{
		std::wstring shortPath(len, L'\0');
		DWORD written = GetShortPathNameW(wide.c_str(), &shortPath[0], len);
		if (written > 0 && written < len)
		{
			shortPath.resize(written);
			if (AnsiFromWide(shortPath, ansi))
				return ansi;
		}
	}
	return std::string();
}
#endif // WIN

static bool FileExists(const std::string& utf8Path)
{
	if (utf8Path.empty())
		return false;
#if WIN
	DWORD attributes = GetFileAttributesW(WideFromUTF8(utf8Path).c_str());
	return attributes != INVALID_FILE_ATTRIBUTES && (attributes & FILE_ATTRIBUTE_DIRECTORY) == 0;
#else
	struct stat info;
	return stat(utf8Path.c_str(), &info) == 0 && S_ISREG(info.st_mode);
#endif
}

/// The known_hosts file libgit2 checks SSH host keys against.
static std::string KnownHostsFile()
{
	std::string path = "~/.ssh/known_hosts";
	git_buf home = GIT_BUF_INIT;
	if (git_libgit2_opts(GIT_OPT_GET_HOMEDIR, &home) == 0 && home.ptr != NULL && home.size > 0)
	{
		std::string dir(home.ptr, home.size);
#if WIN
		// a list of the candidates (%HOME%, %HOMEDRIVE%%HOMEPATH%, %USERPROFILE%) that exist, of which libgit2 uses the first
		dir = dir.substr(0, dir.find(';'));
#endif
		if (!dir.empty() && dir.back() != '/' && dir.back() != '\\')
			dir += "/";
		path = PathString(dir + ".ssh/known_hosts").native();
	}
	git_buf_dispose(&home);
	return path;
}

/// Formats a SHA-256 host key fingerprint the way OpenSSH shows it.
static std::string SHA256Fingerprint(const unsigned char* hash)
{
	static const char* digits = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
	std::string result = "SHA256:";
	for (int i = 0; i < 32; i += 3)
	{
		unsigned int n = hash[i] << 16;
		if (i + 1 < 32)
			n |= hash[i + 1] << 8;
		if (i + 2 < 32)
			n |= hash[i + 2];
		result += digits[(n >> 18) & 63];
		result += digits[(n >> 12) & 63];
		if (i + 1 < 32)
			result += digits[(n >> 6) & 63];
		if (i + 2 < 32)
			result += digits[n & 63];
	}
	return result;
}

RemoteConnector::RemoteConnector(WolframLibraryData libData, git_repository* repo, const char* remoteName, const char* privateKeyFile)
	: remoteName_(remoteName == NULL ? "" : remoteName)
	, keyFile_(privateKeyFile == NULL ? "" : privateKeyFile)
	, libData_(libData)
{
	git_remote_init_callbacks(&callbacks_, GIT_REMOTE_CALLBACKS_VERSION);
	callbacks_.credentials = &AcquireCredsCallback;
	callbacks_.certificate_check = &CertificateCheckCallback;
	callbacks_.push_update_reference = &PushUpdateReferenceCallback;
	callbacks_.payload = this;
	callbacks_.transfer_progress = &TransferProgressCallback;
	callbacks_.sideband_progress = &SidebandProgressCallback;

	// Like git, use the proxy given by the http.proxy or remote.<name>.proxy settings, or by the
	// http_proxy, https_proxy and no_proxy environment variables, if any.
	git_proxy_options_init(&proxyOptions_, GIT_PROXY_OPTIONS_VERSION);
	proxyOptions_.type = GIT_PROXY_AUTO;

	if (!remoteName || git_remote_lookup(&remote_, repo, remoteName))
		remote_ = NULL;

	isValidRemote_ = (remote_ != NULL);
}

RemoteConnector::~RemoteConnector()
{
	if (remote_)
		git_remote_free(remote_);
}


bool RemoteConnector::clone(git_repository** repo, const char* uri, const char* localPath, git_clone_options* options, const MLExpr& progressFunction)
{
	options->fetch_opts.callbacks = callbacks_;
	options->fetch_opts.proxy_opts = proxyOptions_;
	progressFunction_ = progressFunction;

	skipSshAgent_ = false;
	resetAttempt_();
	git_error_clear();
	int err = git_clone(repo, uri, localPath, options);
	if (err != 0 && shouldRetryWithoutAgent_())
	{
		resetAttempt_();
		err = git_clone(repo, uri, localPath, options);
	}
	if (err != 0)
		explainFailure_();
	progressFunction_ = MLExpr();
	return (err == 0);
}

bool RemoteConnector::connect_(git_direction direction)
{
	skipSshAgent_ = false;
	resetAttempt_();
	git_error_clear();
	int result = git_remote_connect(remote_, direction, &callbacks_, &proxyOptions_, NULL);
	if (result != 0 && shouldRetryWithoutAgent_())
	{
		resetAttempt_();
		result = git_remote_connect(remote_, direction, &callbacks_, &proxyOptions_, NULL);
	}
	if (result != 0)
		explainFailure_();
	return (result == 0);
}

void RemoteConnector::resetAttempt_()
{
	triedDefaultCredentials_ = false;
	httpAuthFailure_.clear();
	triedSshAgent_ = false;
	triedKeyFile_ = false;
	rejectedHostKey_.clear();
	pushRejection_.clear();
}

/// ssh-agent authentication normally either succeeds or fails with GIT_EAUTH, and then libgit2 asks for
/// the next credentials (the key file) by itself. But some agent failures, like a protocol error, abort
/// the whole connection. Only then try once more, with the key file alone. A failure that has nothing to
/// do with the agent (the repo doesn't exist, the user aborted, ...) is reported as it is.
bool RemoteConnector::shouldRetryWithoutAgent_()
{
	if (!triedSshAgent_ || triedKeyFile_ || skipSshAgent_ || !FileExists(keyFile_))
		return false;
	if (libData_ && libData_->AbortQ())
		return false;
	const git_error* error = git_error_last();
	if (error == NULL || error->klass != GIT_ERROR_SSH || error->message == NULL ||
			strncmp(error->message, "error authenticating", strlen("error authenticating")) != 0)
		return false;
	skipSshAgent_ = true;
	return true;
}

void RemoteConnector::explainFailure_()
{
	// libgit2 just says "invalid or unknown remote ssh hostkey"
	if (!rejectedHostKey_.empty())
		git_error_set_str(GIT_ERROR_SSH, rejectedHostKey_.c_str());

	// If libgit2 declined to use the default credentials (see AcquireCredsCallback), it just says "request failed
	// with status code: 401"
	const git_error* error = git_error_last();
	static const char unauthorized[] = "request failed with status code: 401";
	if (!httpAuthFailure_.empty() && error != NULL && error->klass == GIT_ERROR_HTTP && error->message != NULL &&
			strncmp(error->message, unauthorized, strlen(unauthorized)) == 0)
		git_error_set_str(GIT_ERROR_HTTP, httpAuthFailure_.c_str());
}

/// Whether url has a password in it (scheme://user:password@host/...). libgit2 gives the credentials callback the URL
/// with the credentials in it, and only a URL with a password has credentials that the remote can reject: with a
/// user name alone, it sends an empty password (or, with WinHTTP, nothing).
static bool UrlHasPassword(const char* url)
{
	const char* authority = (url != NULL) ? strstr(url, "://") : NULL;
	if (authority == NULL)
		return false;
	authority += 3;
	std::string userInfo(authority, strcspn(authority, "/?#"));
	size_t at = userInfo.rfind('@');
	return at != std::string::npos && userInfo.find(':') < at;
}

/// Why GitLink can't authenticate with an HTTP(S) remote: it can only use the credentials in the URL, and on Windows
/// the current user's for sites in the zones that libgit2 allows (windowsSignInDeclined if it didn't for this one).
/// Doesn't show the URL, which may contain a password.
static std::string HttpAuthFailure(const char* url, bool windowsSignInDeclined)
{
	static const char windowsSignIn[] = "GitLink signs in as the current Windows user (NTLM or Negotiate) only to "
		"sites in the Local intranet or Trusted sites security zone (Internet Options > Security)";
	if (UrlHasPassword(url))
	{
		std::string message = "the remote rejected the credentials in its URL";
		if (windowsSignInDeclined)
			message += std::string(", and ") + windowsSignIn;
		return message;
	}

	std::string message = "the remote requires authentication, and GitLink can't ask for a user name or password. ";
	if (windowsSignInDeclined)
		message += std::string(windowsSignIn) + ": add the site to one of these zones, or use";
	else
		message += "Use";
	return message + " an SSH URL instead, with a key in ssh-agent or $GitCredentialsFile. A user name and an access "
		"token can also be put in the URL (https://user:token@host/...), but the token is then stored in plain text in "
		"the repository's .git/config and shown by GitProperties, so give it as few permissions as possible";
}

// A credentials callback must either create a credential and return 0, or return an error (or
// GIT_PASSTHROUGH): libgit2 crashes on HTTP(S) remotes if it returns 0 without one. Every path below
// either creates one or sets an error message that says why there's none.
int RemoteConnector::AcquireCredsCallback(git_credential** cred, const char* url, const char* username, unsigned int allowed_types, void* payload)
{
	RemoteConnector* connector = static_cast<RemoteConnector*>(payload);
	bool http = url != NULL && (strncmp(url, "http://", 7) == 0 || strncmp(url, "https://", 8) == 0);

	// SSH asks for the user name first if the URL doesn't have one (ssh://host/path or host:path).
	if ((allowed_types & GIT_CREDENTIAL_USERNAME) != 0)
		return git_credential_username_new(cred, (username != NULL && *username != '\0') ? username : "git");

	if ((allowed_types & GIT_CREDENTIAL_SSH_KEY) != 0)
		return connector->sshKeyCredentials_(cred, username);

	// Negotiate (Kerberos) or NTLM authentication with the current user's Windows credentials (only WinHTTP
	// offers it). Leave the decision to libgit2, which only uses them for sites in the Local Machine, Intranet or
	// Trusted zones: any server that asks for NTLM would get the user's credentials otherwise. If it declines,
	// the failure is explained (explainFailure_).
	if ((allowed_types & GIT_CREDENTIAL_DEFAULT) != 0 && !connector->triedDefaultCredentials_)
	{
		connector->triedDefaultCredentials_ = true;
		if (http)
			connector->httpAuthFailure_ = HttpAuthFailure(url, true);
		return GIT_PASSTHROUGH;
	}

	if (http)
		git_error_set_str(GIT_ERROR_HTTP, HttpAuthFailure(url, false).c_str());
	else
		git_error_set_str(GIT_ERROR_SSH, "the SSH server doesn't accept public key authentication, which is the "
			"only kind GitLink supports");
	return GIT_EAUTH;
}

/// Offers each source of SSH keys once: first ssh-agent, then the key file ($GitCredentialsFile).
int RemoteConnector::sshKeyCredentials_(git_credential** cred, const char* username)
{
	if (!triedSshAgent_ && !skipSshAgent_)
	{
		triedSshAgent_ = true;
		return git_credential_ssh_key_from_agent(cred, username);
	}

	if (!triedKeyFile_ && FileExists(keyFile_))
	{
		triedKeyFile_ = true;
		std::string privateKey = keyFile_;
		std::string publicKey = keyFile_ + ".pub";
		bool hasPublicKey = FileExists(publicKey);
#if WIN
		privateKey = KeyFileNameForLibssh2(privateKey);
		if (hasPublicKey)
			publicKey = KeyFileNameForLibssh2(publicKey);
		hasPublicKey = hasPublicKey && !publicKey.empty();
		if (privateKey.empty())
		{
			std::string message = "the key file " + keyFile_ + " can't be read, because its path contains characters "
				"that the system's code page can't represent. Move it, and set $GitCredentialsFile accordingly, or add the key to ssh-agent";
			git_error_set_str(GIT_ERROR_SSH, message.c_str());
			return GIT_EAUTH;
		}
#endif
		return git_credential_ssh_key_new(cred, username, hasPublicKey ? publicKey.c_str() : NULL, privateKey.c_str(), "");
	}

	std::string message = "SSH authentication";
	if (username != NULL && *username != '\0')
		message += std::string(" as \"") + username + "\"";
	message += " failed: ";
	if (triedSshAgent_)
		message += "ssh-agent isn't running or has no key that the server accepts, and ";
	if (triedKeyFile_)
		message += "the server didn't accept the key file " + keyFile_ + " (if it is protected by a passphrase, "
			"add it to ssh-agent, e.g., with ssh-add: GitLink can't ask for passphrases)";
	else if (keyFile_.empty())
		message += "no key file was given ($GitCredentialsFile)";
	else
		message += "the key file " + keyFile_ + " ($GitCredentialsFile) doesn't exist";
	git_error_set_str(GIT_ERROR_SSH, message.c_str());
	return GIT_EAUTH;
}

int RemoteConnector::CertificateCheckCallback(git_cert* cert, int valid, const char* host, void* payload)
{
	RemoteConnector* connector = static_cast<RemoteConnector*>(payload);

	// Leave the decision to libgit2: HTTPS certificates are checked against the system's certificate store,
	// and SSH host keys against ~/.ssh/known_hosts. But explain why it rejected an SSH host key.
	if (!valid && cert != NULL && cert->cert_type == GIT_CERT_HOSTKEY_LIBSSH2)
	{
		const git_cert_hostkey* hostkey = reinterpret_cast<const git_cert_hostkey*>(cert);
		std::string message = std::string("the SSH host key of ") + (host != NULL ? host : "the remote");
		if ((hostkey->type & GIT_CERT_SSH_SHA256) != 0)
			message += " (" + SHA256Fingerprint(hostkey->hash_sha256) + ")";
		message += " is not in " + KnownHostsFile() + ", or doesn't match the key recorded there. If you trust "
			"this host, connect to it once with ssh or git to add its key, then try again";
		connector->rejectedHostKey_ = message;
	}
	// WinHTTP clears its error before calling this callback, and without a new one it reports "user cancelled
	// certificate check". libgit2's own HTTP client restores its error and discards this one.
	if (!valid && cert != NULL && cert->cert_type == GIT_CERT_X509)
	{
		std::string message = std::string("the TLS certificate of ") + (host != NULL ? host : "the remote") +
			" is invalid or not trusted by the system";
		git_error_set_str(GIT_ERROR_HTTP, message.c_str());
	}
	return GIT_PASSTHROUGH;
}

int RemoteConnector::PushUpdateReferenceCallback(const char* refname, const char* status, void* payload)
{
	RemoteConnector* connector = static_cast<RemoteConnector*>(payload);

	// status is NULL if the remote updated the reference, or else the reason it didn't.
	if (status != NULL && connector->pushRejection_.empty())
		connector->pushRejection_ = std::string(refname != NULL ? refname : "") + ": " + status;
	return 0;
}

int RemoteConnector::TransferProgressCallback(const git_indexer_progress* stats, void* payload)
{
	RemoteConnector* connector = static_cast<RemoteConnector*>(payload);
	if (connector->libData_ && connector->libData_->AbortQ())
		return -1;
	if (std::chrono::steady_clock::now() - connector->lastProgressCheckpoint_ < std::chrono::milliseconds(200))
		return 0;
	if (!connector->progressFunction_.isNull() && !connector->progressFunction_.testSymbol("None"))
	{
		MLHelper helper(connector->libData_->getMathLink(connector->libData_));
		helper.beginFunction("EvaluatePacket");
		helper.beginFunction(connector->progressFunction_);
		helper.beginFunction("Association");

		helper.putRule("TotalObjects");
		helper.putMint((mint) stats->total_objects);

		helper.putRule("IndexedObjects");
		helper.putMint((mint) stats->indexed_objects);

		helper.putRule("ReceivedObjects");
		helper.putMint((mint) stats->received_objects);

		helper.putRule("LocalObjects");
		helper.putMint((mint) stats->local_objects);

		helper.putRule("TotalDeltas");
		helper.putMint((mint) stats->total_deltas);

		helper.putRule("IndexedDeltas");
		helper.putMint((mint) stats->indexed_deltas);

		helper.processAndIgnore(connector->libData_);

		connector->lastProgressCheckpoint_ = std::chrono::steady_clock::now();
	}
	return 0;
}

int RemoteConnector::SidebandProgressCallback(const char* str, int len, void* payload)
{
	RemoteConnector* connector = static_cast<RemoteConnector*>(payload);
	if (connector->libData_ && connector->libData_->AbortQ())
		return -1;
	return 0;
}
