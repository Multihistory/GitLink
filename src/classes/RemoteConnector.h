#ifndef RemoteConnector_h_
#define RemoteConnector_h_ 1

#include <string>
#include <chrono>

#include "git2.h"
#include "WolframLibrary.h"
#include "MLExpr.h"

/// Manages all of the connectors in libgit2, including all of the callbacks.
class RemoteConnector
{
public:
	RemoteConnector(WolframLibraryData libData, git_repository* repo, const char* remoteName, const char* theKeyFile);
	~RemoteConnector();

	// callbacks_.payload points to this object, so it must not be copied
	RemoteConnector(const RemoteConnector&) = delete;
	RemoteConnector& operator=(const RemoteConnector&) = delete;

	bool fetch() { return connect_(GIT_DIRECTION_FETCH); };
	bool push() { return connect_(GIT_DIRECTION_PUSH); };
	bool clone(git_repository** repo, const char* uri, const char* localPath, git_clone_options* options, const MLExpr& progressFunction);

	git_remote* remote() const { return remote_; };
	const git_remote_callbacks& callbacks() const { return callbacks_; };
	const git_proxy_options& proxyOptions() const { return proxyOptions_; };
	bool isValidRemote() const { return isValidRemote_; };

	/// The first reference update the remote refused in the last push, as "<reference>: <reason>",
	/// or an empty string if it accepted them all.
	const std::string& pushRejection() const { return pushRejection_; };

private:
	static int AcquireCredsCallback(git_credential** cred, const char* url, const char* username, unsigned int allowed_types, void* payload);
	static int CertificateCheckCallback(git_cert* cert, int valid, const char* host, void* payload);
	static int PushUpdateReferenceCallback(const char* refname, const char* status, void* payload);
	static int TransferProgressCallback(const git_indexer_progress* stats, void* payload);
	static int SidebandProgressCallback(const char* str, int len, void* payload);
	bool connect_(git_direction direction);

	void resetAttempt_();
	bool shouldRetryWithoutAgent_();
	void explainFailure_();
	int sshKeyCredentials_(git_credential** cred, const char* username);

	std::string remoteName_;
	std::string keyFile_;
	WolframLibraryData libData_ = NULL;
	bool triedDefaultCredentials_ = false;
	bool triedSshAgent_ = false;
	bool triedKeyFile_ = false;
	bool skipSshAgent_ = false;
	std::string rejectedHostKey_;
	std::string httpAuthFailure_; // why authentication failed, if libgit2 declines to use the default credentials
	std::string pushRejection_;
	git_remote* remote_ = NULL;
	git_remote_callbacks callbacks_;
	git_proxy_options proxyOptions_;
	MLExpr progressFunction_;
	std::chrono::steady_clock::time_point lastProgressCheckpoint_ = std::chrono::steady_clock::now();
	bool isValidRemote_;
};

#endif // RemoteConnector_h_
