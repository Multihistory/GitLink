#ifndef MLHelper_h_
#define MLHelper_h_ 1

#include <deque>
#include <string>
#include <cstring>

#include "PathString.h"

class GitLinkRepository;
class MLExpr;
class Signature;

class MLHelper
{
public:
	MLHelper(MLINK lnk);
	MLHelper(MLEnvironment env, MLExpr& expr);
	~MLHelper();

	void processAndIgnore(WolframLibraryData libData);

	void beginFunction(const char* head);
	void beginFunction(const MLExpr& expr);
	void endFunction();
	void endAllFunctions();

	void beginList() { beginFunction("List"); };
	void endList() { endFunction(); };

	void putString(const char* value);
	void putString(const std::string& value) { putString(value.c_str()); };
	void putString(const PathString& value) { putString(value.native()); };
	void putSymbol(const char* value);
	void putMint(mint value);
	void putInt(int value);
	void putOid(const git_oid& value);
	void putRepo(const GitLinkRepository& repo);
	void putGitObject(const git_oid& value, const GitLinkRepository& repo);
	void putGitObject(const git_oid& value, const std::string& repoKey);
	void putExpr(const MLExpr& expr);
	void putMessage(const char* symbol, const char* tag);
	void putBlobUTF8String(const git_blob* value);
	void putBlobByteString(const git_blob* value);

	void putRule(const char* key);
	void putRule(const char* key, int value); // boolean
	void putRule(const char* key, double value);
	void putRule(const char* key, const MLExpr& value);
	void putRule(const char* key, const git_time& value);
	void putRule(const char* key, const char* value, const char* symbolFallback = "$Failed");
	void putRule(const char* key, const std::string& value) { putRule(key, value.c_str()); };
	void putRule(const char* key, const PathString& value) { putRule(key, value.native()); };
	void putRule(const char* key, const git_oid& value);
	void putRule(const char* key, const git_oid& value, const GitLinkRepository& repo);
	void putRule(const char* key, git_repository_state_t value);
	void putRule(const char* key, const Signature& value);

private:
	MLINK lnk_;
	std::deque<MLINK> tmpLinks_;
	std::deque<int> argCounts_;
	std::deque<bool> unfinishedRule_;

	inline void incrementArgumentCount_() { if (unfinishedRule_.front()) unfinishedRule_.front() = false; else argCounts_.front()++; };
};

/// Reads a string (or the name of a symbol) from the link.  If the next expression is neither, the string is NULL
/// and the expression is skipped, so that the link stays usable for the following arguments.
class MLString
{
public:
	MLString(MLINK lnk) : str_(NULL), len_(0), lnk_(lnk)
	{
		if (lnk == NULL)
			return;
		int unused;
		MLMARK mark = MLCreateMark(lnk);
		if (!MLGetUTF8String(lnk, &str_, &len_, &unused))
		{
			str_ = NULL;
			len_ = 0;
			MLClearError(lnk);
			MLSeekToMark(lnk, mark, 0);
			MLTransferExpression(NULL, lnk);
			MLClearError(lnk);
		}
		MLDestroyMark(lnk, mark);
	};
	virtual ~MLString()
	{
		if (str_ != NULL)
			MLReleaseUTF8String(lnk_, str_, len_);
	};

	const char* str() const {return (const char*) str_; };
	int length() const { return len_; };
	operator const char*() const { return (const char*)str_; };

private:
	const unsigned char* str_;
	int len_;
	MLINK lnk_;
};

class MLBoolean : MLString
{
public:
	MLBoolean(MLINK lnk) : MLString(lnk) { };
	virtual ~MLBoolean() { };

	operator bool() const { return (str() != NULL && strcmp(str(), "True") == 0);}
};

class MLAutoMark
{
public:
	MLAutoMark(MLINK lnk, bool rewindOnDestroy) :
		rewindOnDestroy_(rewindOnDestroy), lnk_(lnk), mark_(lnk ? MLCreateMark(lnk) : NULL)
	{ };

	~MLAutoMark()
	{
		if (lnk_ == NULL)
			return;
		if (rewindOnDestroy_)
			rewind();
		MLDestroyMark(lnk_, mark_);
		MLClearError(lnk_);
	}

	void rewind() { if (lnk_) MLSeekToMark(lnk_, mark_, 0); };

private:
	bool rewindOnDestroy_;
	MLINK lnk_;
	MLMARK mark_;
};

extern void MLHandleError(WolframLibraryData libData, const char* functionName,
							const char* messageName, const char* param = NULL,
							const char* param2 = NULL);

/// Puts a string that comes from git or from the user, which is normally UTF-8.  git doesn't require UTF-8 (e.g.,
/// commit messages in i18n.commitEncoding, or file names), so bytes that aren't valid UTF-8 are put as a byte
/// string (characters 0-255, i.e. read as Latin-1) rather than failing and breaking the link.  NULL puts $Failed.
extern int MLPutGitString(MLINK lnk, const char* str, size_t len);
inline int MLPutGitString(MLINK lnk, const char* str) { return MLPutGitString(lnk, str, str ? strlen(str) : 0); }

/// The library writes and reads some GitLink` symbols (GitRepo, GitObject) by name.  The kernel resolves an
/// unqualified name in the caller's $Context and $ContextPath, which needn't contain GitLink` (e.g. in a package
/// that loads GitLink privately), so these return the fully qualified name of such a symbol, and the name unchanged
/// otherwise.
extern const char* MLQualifiedSymbolName(const char* name);
/// Whether the symbol name read from a link names the symbol 'name' (e.g. "GitLink`GitObject" or "GitObject" for
/// "GitObject", as the kernel only writes the context of a symbol that isn't on $ContextPath).
extern bool MLSymbolNameMatchQ(const char* linkName, const char* name);

extern MLExpr MLToExpr(WolframLibraryData libData, const MLExpr& expr);
/// Converts str to lower case the way the kernel's ToLowerCase does. Fails if the kernel doesn't give a string back,
/// e.g., because the user aborted the evaluation (then every later evaluation gives $Aborted, too).
extern bool MLToLower(WolframLibraryData libData, const std::string& str, std::string& lower);
extern std::string MLGetCPPString(MLINK lnk);

inline int MLGetMint(MLINK mlp, mint* mp)
{
	mlint64 i;
	int result = MLGetInteger64(mlp, &i);
	*mp = (mint) i;
	return result;
}

inline int MLPutMint(MLINK mlp, mint w)
{
	return MLPutInteger64(mlp, (mlint64) w);
}

const char* OtypeToString(git_object_t otype);

/// The name of a git_repository_state (as GitProperties gives the "State"), e.g., "Merge" or "None"
const char* RepoStateName(int state);

/// The message of the last libgit2 error, or fallback if libgit2 didn't set one (call git_error_clear() before the
/// operation, so that an earlier error isn't taken for its failure)
const char* gitErrorMessage(const char* fallback);
#endif // MLHelper_h_
