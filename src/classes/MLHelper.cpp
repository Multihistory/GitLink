#include "mathlink.h"
#include "git2.h"
#include "WolframLibrary.h"
#include "MLHelper.h"
#include "GitLinkRepository.h"
#include "Signature.h"
#include <climits>
#include <cstdint>
#include <ctime>

static bool isValidUTF8(const unsigned char* s, size_t len)
{
	size_t i = 0;
	while (i < len)
	{
		unsigned char c = s[i];
		size_t n;
		unsigned int min;
		if (c < 0x80)
		{
			i++;
			continue;
		}
		else if (c >= 0xC2 && c <= 0xDF)
			n = 1, min = 0x80;
		else if (c >= 0xE0 && c <= 0xEF)
			n = 2, min = 0x800;
		else if (c >= 0xF0 && c <= 0xF4)
			n = 3, min = 0x10000;
		else
			return false;
		if (len - i <= n)
			return false;
		unsigned int code = c & (0x3F >> n);
		for (size_t j = 1; j <= n; j++)
		{
			if ((s[i + j] & 0xC0) != 0x80)
				return false;
			code = (code << 6) | (s[i + j] & 0x3F);
		}
		if (code < min || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF))
			return false;
		i += n + 1;
	}
	return true;
}

int MLPutGitString(MLINK lnk, const char* str, size_t len)
{
	if (str == NULL || len > (size_t)INT_MAX)
		return MLPutSymbol(lnk, "$Failed");
	const unsigned char* bytes = (const unsigned char*)str;
	if (isValidUTF8(bytes, len) && MLPutUTF8String(lnk, bytes, (int)len))
		return 1;
	MLClearError(lnk);
	if (MLPutByteString(lnk, bytes, (int)len))
		return 1;
	MLClearError(lnk);
	return MLPutSymbol(lnk, "$Failed");
}

const char* MLQualifiedSymbolName(const char* name)
{
	if (name == NULL)
		return name;
	if (strcmp(name, "GitRepo") == 0)
		return "GitLink`GitRepo";
	if (strcmp(name, "GitObject") == 0)
		return "GitLink`GitObject";
	return name;
}

bool MLSymbolNameMatchQ(const char* linkName, const char* name)
{
	if (linkName == NULL || name == NULL)
		return false;
	if (strcmp(linkName, name) == 0)
		return true;
	static const char gitLinkContext[] = "GitLink`";
	const size_t contextLength = sizeof(gitLinkContext) - 1;
	return strchr(name, '`') == NULL && strncmp(linkName, gitLinkContext, contextLength) == 0 &&
		strcmp(linkName + contextLength, name) == 0;
}

/// The symbol to write as the head of a message issued for the function 'functionName': the GitLink` symbol of that
/// name, so that the message finds its text and no symbol is created in the caller's context.  Some callers name C
/// functions which aren't GitLink` symbols; their messages are issued for the public function that uses them, or
/// for the library function itself if there are several.
static std::string messageSymbol(const char* functionName)
{
	static const struct { const char* name; const char* symbol; } internalFunctions[] = {
		{ "CherryPick",			"GitLink`GitCherryPick" },
		{ "GitCheckoutHead",	"GitLink`GitCheckoutReference" },
		{ "GitSetHead",			"GL`GitSetHead" },
		{ "GitDiffTrees",		"GL`GitDiffTrees" },
	};

	if (functionName == NULL || functionName[0] == '\0')
		return "General";
	if (strchr(functionName, '`') != NULL || strcmp(functionName, "General") == 0)
		return functionName;
	for (const auto& f : internalFunctions)
		if (strcmp(functionName, f.name) == 0)
			return f.symbol;
	return std::string("GitLink`") + functionName;
}

MLHelper::MLHelper(MLINK lnk) :
	lnk_(lnk), unfinishedRule_(false)
{
	tmpLinks_.push_front(lnk);
	argCounts_.push_front(0);
	unfinishedRule_.push_front(false);
}

MLHelper::MLHelper(MLEnvironment env, MLExpr& expr) :
	lnk_(expr.initializeLink(env)), unfinishedRule_(false)
{
	tmpLinks_.push_front(lnk_);
	argCounts_.push_front(0);
	unfinishedRule_.push_front(false);
}

MLHelper::~MLHelper()
{
	endAllFunctions();
}

void MLHelper::processAndIgnore(WolframLibraryData libData)
{
	endAllFunctions();
	libData->processWSLINK(lnk_);

	while (true)
	{
		switch(MLNextPacket(lnk_))
		{
			case ILLEGALPKT:	break;
			case RETURNPKT:		MLNewPacket(lnk_); break;
			default:			MLNewPacket(lnk_); continue;
		}
		break;
	}
}

void MLHelper::beginFunction(const char* head)
{
	int err;
	tmpLinks_.push_front(MLLoopbackOpen(MLLinkEnvironment(lnk_), &err));
	argCounts_.push_front(0);
	unfinishedRule_.push_front(false);
	MLPutSymbol(tmpLinks_.front(), MLQualifiedSymbolName(head));
}

void MLHelper::beginFunction(const MLExpr& head)
{
	int err;
	tmpLinks_.push_front(MLLoopbackOpen(MLLinkEnvironment(lnk_), &err));
	argCounts_.push_front(0);
	unfinishedRule_.push_front(false);
	head.putToLink(tmpLinks_.front());
}

void MLHelper::endFunction()
{
	MLINK loopbackLink = tmpLinks_.front();
	int argCount = argCounts_.front();
	tmpLinks_.pop_front();
	argCounts_.pop_front();
	unfinishedRule_.pop_front();

	MLINK destLink = tmpLinks_.front();
	MLPutNext(destLink, MLTKFUNC);
	MLPutArgCount(destLink, argCount);
	MLTransferExpression(destLink, loopbackLink);
	for (int i = 0; i < argCount; i++)
		MLTransferExpression(destLink, loopbackLink);
	MLClose(loopbackLink);
	incrementArgumentCount_();
}

void MLHelper::endAllFunctions()
{
	while (tmpLinks_.front() != lnk_)
		endFunction();
}

void MLHelper::putString(const char* value)
{
	MLPutGitString(tmpLinks_.front(), value);
	incrementArgumentCount_();
}

void MLHelper::putSymbol(const char* value)
{
	MLPutSymbol(tmpLinks_.front(), MLQualifiedSymbolName(value));
	incrementArgumentCount_();
}

void MLHelper::putMint(mint value)
{
	MLPutMint(tmpLinks_.front(), value);
	incrementArgumentCount_();
}

void MLHelper::putInt(int value)
{
	MLPutInteger(tmpLinks_.front(), value);
	incrementArgumentCount_();
}

void MLHelper::putOid(const git_oid& value)
{
	char buf[GIT_OID_SHA1_HEXSIZE + 1];
	git_oid_tostr(buf, GIT_OID_SHA1_HEXSIZE + 1, &value);
	MLPutString(tmpLinks_.front(), buf);
	incrementArgumentCount_();
}

void MLHelper::putRepo(const GitLinkRepository& repo)
{
	MLINK lnk = tmpLinks_.front();
	MLPutFunction(lnk, "GitLink`GitRepo", 1);
	repo.writeProperties(lnk, true);
	incrementArgumentCount_();
}

void MLHelper::putGitObject(const git_oid& value, const GitLinkRepository& repo)
{
	beginFunction("GitLink`GitObject");
	putOid(value);
	putRepo(repo);
	endFunction();
}

void MLHelper::putExpr(const MLExpr& expr)
{
	MLINK lnk = tmpLinks_.front();
	expr.putToLink(lnk);
	incrementArgumentCount_();
}

void MLHelper::putMessage(const char* symbol, const char* tag)
{
	beginFunction("MessageName");
	putSymbol(messageSymbol(symbol).c_str());
	putString(tag);
	endFunction();
}

void MLHelper::putBlobUTF8String(const git_blob* blob)
{
	MLINK lnk = tmpLinks_.front();
	MLPutGitString(lnk, (const char*)git_blob_rawcontent(blob), (size_t)git_blob_rawsize(blob));
	incrementArgumentCount_();
}

void MLHelper::putBlobByteString(const git_blob* blob)
{
	MLINK lnk = tmpLinks_.front();
	// MLPutByteString takes a long, but strings of more than INT_MAX bytes don't work (the kernel runs out of
	// memory, or MathLink crashes): don't truncate or pass on a larger blob.
	const git_object_size_t size = git_blob_rawsize(blob);
	if (size > (git_object_size_t)INT_MAX)
		MLPutSymbol(lnk, "$Failed");
	else
		MLPutByteString(lnk, (const unsigned char*)git_blob_rawcontent(blob), (long)size);
	incrementArgumentCount_();
}


void MLHelper::putRule(const char* key)
{
	MLINK lnk = tmpLinks_.front();
	MLPutFunction(lnk, "Rule", 2);
	MLPutGitString(lnk, key);
	argCounts_.front()++;
	unfinishedRule_.front() = true;
}

void MLHelper::putRule(const char* key, int value)
{
	MLINK lnk = tmpLinks_.front();
	MLPutFunction(lnk, "Rule", 2);
	MLPutGitString(lnk, key);
	MLPutSymbol(lnk, value ? "True" : "False");
	incrementArgumentCount_();
}

void MLHelper::putRule(const char* key, double value)
{
	MLINK lnk = tmpLinks_.front();
	MLPutFunction(lnk, "Rule", 2);
	MLPutGitString(lnk, key);
	MLPutDouble(lnk, value);
	incrementArgumentCount_();
}

void MLHelper::putRule(const char* key, const MLExpr& expr)
{
	MLINK lnk = tmpLinks_.front();
	MLPutFunction(lnk, "Rule", 2);
	MLPutGitString(lnk, key);
	expr.putToLink(lnk);
	incrementArgumentCount_();
}

void MLHelper::putRule(const char* key, const git_time& value)
{
	// The date and time in the signature's own time zone (which is what the TimeZone below says), i.e. the UTC
	// fields of the time shifted by the offset.  Not localtime(), which gives the machine's time zone.
	const git_time_t offsetSeconds = (git_time_t)value.offset * 60;
	struct tm fields;
	bool haveFields = false;
	if (offsetSeconds >= 0 ? value.time <= INT64_MAX - offsetSeconds : value.time >= INT64_MIN - offsetSeconds)
	{
		const git_time_t shifted = value.time + offsetSeconds;
		const time_t t = (time_t)shifted;
		if ((git_time_t)t == shifted)
		{
#if WIN
			haveFields = (gmtime_s(&fields, &t) == 0);
#else
			haveFields = (gmtime_r(&t, &fields) != NULL);
#endif
		}
	}

	MLINK lnk = tmpLinks_.front();
	MLPutFunction(lnk, "Rule", 2);
	MLPutGitString(lnk, key);
	MLPutFunction(lnk, "DateObject", 2);
	MLPutFunction(lnk, "List", 6);
	if (haveFields)
	{
		MLPutInteger(lnk, fields.tm_year + 1900);
		MLPutInteger(lnk, fields.tm_mon + 1);
		MLPutInteger(lnk, fields.tm_mday);
		MLPutInteger(lnk, fields.tm_hour);
		MLPutInteger(lnk, fields.tm_min);
		MLPutInteger(lnk, fields.tm_sec);
	}
	else
	{
		// The C library can't represent the time (e.g., gmtime_s rejects times before 1970, and every gmtime fails
		// for years that overflow an int), but the kernel normalizes out-of-range fields, so give it the epoch plus
		// the offset and the time, which is the same date and time.
		MLPutInteger(lnk, 1970);
		MLPutInteger(lnk, 1);
		MLPutInteger(lnk, 1);
		MLPutInteger(lnk, 0);
		MLPutInteger(lnk, value.offset);
		MLPutInteger64(lnk, (mlint64)value.time);
	}
	MLPutFunction(lnk, "Rule", 2);
	MLPutSymbol(lnk, "TimeZone");
	MLPutReal(lnk, (double)value.offset / 60.);
	incrementArgumentCount_();
}

void MLHelper::putRule(const char* key, const char* value, const char* symbolFallback)
{
	MLINK lnk = tmpLinks_.front();
	MLPutFunction(lnk, "Rule", 2);
	MLPutGitString(lnk, key);
	if (value == NULL)
		MLPutSymbol(lnk, symbolFallback);
	else
		MLPutGitString(lnk, value);
	incrementArgumentCount_();
}

void MLHelper::putRule(const char* key, const git_oid& value)
{
	putRule(key);
	putOid(value);
}

void MLHelper::putRule(const char* key, const git_oid& value, const GitLinkRepository& repo)
{
	putRule(key);
	putGitObject(value, repo);
}

void MLHelper::putRule(const char* key, git_repository_state_t value)
{
	MLINK lnk = tmpLinks_.front();
	MLPutFunction(lnk, "Rule", 2);
	MLPutGitString(lnk, key);

	const char* state;
	switch (value)
	{
		case GIT_REPOSITORY_STATE_MERGE:
			state = "Merge";
			break;
		case GIT_REPOSITORY_STATE_REVERT:
		case GIT_REPOSITORY_STATE_REVERT_SEQUENCE:
			state = "Revert";
			break;
		case GIT_REPOSITORY_STATE_CHERRYPICK:
		case GIT_REPOSITORY_STATE_CHERRYPICK_SEQUENCE:
			state = "CherryPick";
			break;
		case GIT_REPOSITORY_STATE_BISECT:
			state = "Bisect";
			break;
		case GIT_REPOSITORY_STATE_REBASE:
			state = "Rebase";
			break;
		case GIT_REPOSITORY_STATE_REBASE_INTERACTIVE:
			state = "RebaseInteractive";
			break;
		case GIT_REPOSITORY_STATE_REBASE_MERGE:
			state = "RebaseMerge";
			break;
		case GIT_REPOSITORY_STATE_APPLY_MAILBOX:
			state = "ApplyMailbox";
			break;
		case GIT_REPOSITORY_STATE_APPLY_MAILBOX_OR_REBASE:
			state = "ApplyMailboxOrRebase";
			break;
		default:
			state = "None";
			break;
	}
	MLPutString(lnk, state);
	incrementArgumentCount_();
}

void MLHelper::putRule(const char* key, const Signature& value)
{
	putRule(key);
	value.writeAssociation(*this);
}

std::string MLGetCPPString(MLINK lnk)
{
	MLString str(lnk);
	return (str.str() == NULL) ? std::string() : std::string(str.str(), str.length());
}

void MLHandleError(WolframLibraryData libData, const char* functionName, const char* messageName, const char* param, const char* param2)
{
	if (messageName == NULL)
		return;

	MLINK lnk = libData->getMathLink(libData);
	MLPutFunction(lnk, "EvaluatePacket", 1);
	MLPutFunction(lnk, "Message", (param == NULL) ? 1 : ((param2 == NULL) ? 2 : 3));
	MLPutFunction(lnk, "MessageName", 2);
	MLPutSymbol(lnk, messageSymbol(functionName).c_str());
	MLPutGitString(lnk, messageName);
	if (param)
	{
		MLPutGitString(lnk, param);
		if (param2)
			MLPutGitString(lnk, param2);
	}
	libData->processWSLINK(lnk);
	while (true)
	{
		switch(MLNextPacket(lnk))
		{
			case ILLEGALPKT:	return;
			case RETURNPKT:		MLNewPacket(lnk); return;
			default:			MLNewPacket(lnk); continue;
		}
	}
}

MLExpr MLToExpr(WolframLibraryData libData, const MLExpr& expr)
{
	MLINK lnk = libData->getMathLink(libData);
	MLHelper helper(lnk);

	helper.beginFunction("EvaluatePacket");
	helper.putExpr(expr);
	helper.endFunction();
	libData->processWSLINK(lnk);

	while (true)
	{
		switch(MLNextPacket(lnk))
		{
			case ILLEGALPKT:	return MLExpr();
			case RETURNPKT:		return MLExpr(lnk);
			default:			MLNewPacket(lnk);	continue;
		}
	}
}

bool MLToLower(WolframLibraryData libData, const std::string& str, std::string& lower)
{
	lower.clear();
	if (libData->AbortQ())
		return false;

	MLINK lnk = libData->getMathLink(libData);
	MLPutFunction(lnk, "EvaluatePacket", 1);
	MLPutFunction(lnk, "ToLowerCase", 1);
	MLPutGitString(lnk, str.c_str(), str.size());
	libData->processWSLINK(lnk);
	while (true)
	{
		switch(MLNextPacket(lnk))
		{
			case ILLEGALPKT:
				return false;
			case RETURNPKT:
			{
				// $Aborted (which MLGetUTF8String would read as the string "$Aborted") if the user aborted
				MLExpr result(lnk);
				MLNewPacket(lnk);
				if (!result.isString() || result.asString() == NULL || libData->AbortQ())
					return false;
				lower = result.asString();
				return true;
			}
			default:
				MLNewPacket(lnk);
				continue;
		}
	}
}

const char* OtypeToString(git_object_t otype)
{
	switch(otype)
	{
		case GIT_OBJECT_COMMIT:		return "Commit";
		case GIT_OBJECT_TREE:		return "Tree";
		case GIT_OBJECT_BLOB:		return "Blob";
		case GIT_OBJECT_TAG:		return "Tag";
		case GIT_OBJECT_OFS_DELTA:	return "OffsetDelta";
		case GIT_OBJECT_REF_DELTA:	return "ObjectDelta";
		default:					return "None";
	}
}

const char* gitErrorMessage(const char* fallback)
{
	const git_error* error = git_error_last();
	return (error != NULL && error->klass != GIT_ERROR_NONE && error->message != NULL) ? error->message : fallback;
}
