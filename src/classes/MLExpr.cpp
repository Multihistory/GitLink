#include "mathlink.h"
#include "MLExpr.h"
#include "git2.h"
#include "WolframLibrary.h"
#include "MLHelper.h"

MLExpr::MLExpr(MLINK lnk)
	: str_(NULL)
	, len_(0)
	, loopbackLink_(NULL)
{
	int err;
	if (lnk)
	{
		loopbackLink_ = MLLoopbackOpen(MLLinkEnvironment(lnk), &err);
		MLTransferExpression(loopbackLink_, lnk);
	}
}

MLExpr::MLExpr(MLEnvironment mle, ConstructType type, const char* str)
	: str_(NULL)
	, len_(0)
{
	int err;
	loopbackLink_ = MLLoopbackOpen(mle, &err);
	switch(type)
	{
		case eConstructEmptyFunction:
			MLPutFunction(loopbackLink_, MLQualifiedSymbolName(str), 0);
			break;
		case eConstructSymbol:
			MLPutSymbol(loopbackLink_, MLQualifiedSymbolName(str));
			break;
		case eConstructString:
			MLPutGitString(loopbackLink_, str);
			break;
		default:
			MLClose(loopbackLink_);
			loopbackLink_ = NULL;
			break;
	}
}

MLExpr::MLExpr(const MLExpr& expr)
	: str_(NULL)
	, loopbackLink_(NULL)
	, len_(0)
{
	int err;
	if (expr.loopbackLink_ == NULL)
		return;
	loopbackLink_ = MLLoopbackOpen(MLLinkEnvironment(expr.loopbackLink_), &err);
	MLAutoMark mark(expr.loopbackLink_, true);
	MLTransferExpression(loopbackLink_, expr.loopbackLink_);
}

MLExpr::MLExpr(MLExpr&& expr)
	: str_(expr.str_)
	, loopbackLink_(expr.loopbackLink_)
	, len_(expr.len_)
{
	expr.str_ = NULL;
	expr.loopbackLink_ = NULL;
	expr.len_ = 0;
}

MLExpr& MLExpr::operator=(const MLExpr& expr)
{
	if (this == &expr)
		return *this;
	if (str_)
		MLReleaseUTF8String(loopbackLink_, (const unsigned char*)str_, len_);
	if (loopbackLink_)
		MLClose(loopbackLink_);
	loopbackLink_ = NULL;

	str_ = NULL;
	len_ = 0;

	if (expr.loopbackLink_)
	{
		MLAutoMark mark(expr.loopbackLink_, true);
		int err;
		loopbackLink_ = MLLoopbackOpen(MLLinkEnvironment(expr.loopbackLink_), &err);
		MLTransferExpression(loopbackLink_, expr.loopbackLink_);
	}
	return *this;
}

MLExpr& MLExpr::operator=(MLExpr&& expr)
{
	if (this == &expr)
		return *this;
	// e = e.part(i) is common, so the link and the string this held must be released here.
	release_();
	str_ = expr.str_;						expr.str_ = NULL;
	loopbackLink_ = expr.loopbackLink_;		expr.loopbackLink_ = NULL;
	len_ = expr.len_;						expr.len_ = 0;
	return *this;
}

void MLExpr::release_()
{
	if (str_)
		MLReleaseUTF8String(loopbackLink_, (const unsigned char*)str_, len_);
	if (loopbackLink_)
		MLClose(loopbackLink_);
	str_ = NULL;
	len_ = 0;
	loopbackLink_ = NULL;
}

MLINK MLExpr::initializeLink(MLEnvironment env)
{
	int err;
	release_();
	return (loopbackLink_ = MLLoopbackOpen(env, &err));
}

void MLExpr::putToLink(MLINK lnk) const
{
	if (loopbackLink_ == NULL)
	{
		// Put something, so that the caller's argument count stays right.
		MLPutSymbol(lnk, "$Failed");
		return;
	}
	MLAutoMark mark(loopbackLink_, true);
	MLTransferExpression(lnk, loopbackLink_);
}

MLINK MLExpr::putToLoopbackLink() const
{
	int err;
	if (loopbackLink_ == NULL)
		return NULL;
	MLINK loopback = MLLoopbackOpen(MLLinkEnvironment(loopbackLink_), &err);
	MLAutoMark mark(loopbackLink_, true);
	MLTransferExpression(loopback, loopbackLink_);
	return loopback;
}

void MLExpr::append(const MLExpr& expr)
{
	if (!isFunction())
		return; // should assert or something
	int err;
	MLINK oldLoopback = loopbackLink_;
	loopbackLink_ = MLLoopbackOpen(MLLinkEnvironment(oldLoopback), &err);

	int argCount;
	MLGetNext(oldLoopback);
	MLGetArgCount(oldLoopback, &argCount);

	MLPutType(loopbackLink_, MLTKFUNC);
	MLPutArgCount(loopbackLink_, argCount + 1);

	for (int i = 0; i <= argCount; i++)
		MLTransferExpression(loopbackLink_, oldLoopback);
	expr.putToLink(loopbackLink_);

	MLClose(oldLoopback);
}

bool MLExpr::testString(const char* str) const
{
	if (loopbackLink_ == NULL)
		return false;
	MLAutoMark mark(loopbackLink_, true);
	if (MLGetNext(loopbackLink_) == MLTKSTR)
	{
		MLString linkStr(loopbackLink_);
		return (linkStr.str() != NULL && str != NULL && strcmp(linkStr, str) == 0);
	}
	return false;
}

bool MLExpr::testSymbol(const char* sym) const
{
	if (loopbackLink_ == NULL)
		return false;
	MLAutoMark mark(loopbackLink_, true);
	if (MLGetNext(loopbackLink_) == MLTKSYM)
	{
		// The kernel writes GitLink`GitObject rather than GitObject if GitLink` isn't on $ContextPath.
		MLString linkStr(loopbackLink_);
		return MLSymbolNameMatchQ(linkStr, sym);
	}
	return false;
}

bool MLExpr::testHead(const char* sym) const
{
	if (loopbackLink_ == NULL)
		return false;
	{
		MLAutoMark mark(loopbackLink_, true);
		if (MLGetNext(loopbackLink_) != MLTKFUNC)
			return false;
	}
	return part(0).testSymbol(sym);
}

MLExpr MLExpr::part(int i) const
{
	if (loopbackLink_ == NULL || i < 0)
		return MLExpr();
	int argCount = 0;
	MLAutoMark mark(loopbackLink_, true);
	if (MLGetNext(loopbackLink_) != MLTKFUNC || !MLGetArgCount(loopbackLink_, &argCount) || i > argCount)
		return MLExpr();

	// skip the head and the arguments before the i-th
	for (int index = 0; index < i; index++)
		MLTransferExpression(NULL, loopbackLink_);
	return MLExpr(loopbackLink_);
}

int MLExpr::asInt() const
{
	if (loopbackLink_ == NULL)
		return 0;
	MLAutoMark mark(loopbackLink_, true);
	int i;
	return (MLGetInteger(loopbackLink_, &i) == 0) ? 0 : i;
}

mint MLExpr::asMint() const
{
	if (loopbackLink_ == NULL)
		return 0;
	MLAutoMark mark(loopbackLink_, true);
	mint i;
	return (MLGetMint(loopbackLink_, &i) == 0) ? 0 : i;
}

double MLExpr::asDouble() const
{
	if (loopbackLink_ == NULL)
		return 0.;
	MLAutoMark mark(loopbackLink_, true);
	double d;
	return (MLGetDouble(loopbackLink_, &d) == 0) ? 0. : d;
}

const char* MLExpr::asString() const
{
	int unused;
	if (!str_ && loopbackLink_ != NULL)
	{
		MLAutoMark mark(loopbackLink_, true);
		if (!MLGetUTF8String(loopbackLink_, (const unsigned char**) &str_, &len_, &unused))
		{
			str_ = NULL;
			len_ = 0;
		}
	}
	return str_;
}

const git_oid* MLExpr::asOid() const
{
	static git_oid oid;
	if (!str_ && isString())
		asString();
	if (!str_ && testHead("GitObject") && part(1).isString())
	{
		// testHead accepted the head (which may be GitObject or GitLink`GitObject), so skip it and read the SHA
		MLAutoMark mark(loopbackLink_, true);
		int argCount;
		int unused;
		if (MLGetNext(loopbackLink_) == MLTKFUNC && MLGetArgCount(loopbackLink_, &argCount) &&
			MLTransferExpression(NULL, loopbackLink_) &&
			!MLGetUTF8String(loopbackLink_, (const unsigned char**) &str_, &len_, &unused))
		{
			str_ = NULL;
			len_ = 0;
		}
	}
	return (str_ != NULL && git_oid_fromstr(&oid, str_) == 0) ? &oid : NULL;
}

int MLExpr::length() const
{
	if (loopbackLink_ == NULL)
		return 0;
	MLAutoMark mark(loopbackLink_, true);
	int len = 0;
	if (MLGetNext(loopbackLink_) != MLTKFUNC || !MLGetArgCount(loopbackLink_, &len))
		return 0;
	return len;
}

bool MLExpr::isInteger() const
{
	if (loopbackLink_ == NULL)
		return false;
	MLAutoMark mark(loopbackLink_, true);
	return (MLGetNext(loopbackLink_) == MLTKINT);
}

bool MLExpr::isReal() const
{
	if (loopbackLink_ == NULL)
		return false;
	MLAutoMark mark(loopbackLink_, true);
	return (MLGetNext(loopbackLink_) == MLTKREAL);
}

bool MLExpr::isSymbol() const
{
	if (loopbackLink_ == NULL)
		return false;
	MLAutoMark mark(loopbackLink_, true);
	return (MLGetNext(loopbackLink_) == MLTKSYM);
}

bool MLExpr::isString() const
{
	if (loopbackLink_ == NULL)
		return false;
	MLAutoMark mark(loopbackLink_, true);
	return (MLGetNext(loopbackLink_) == MLTKSTR);
}

bool MLExpr::isFunction() const
{
	if (loopbackLink_ == NULL)
		return false;
	MLAutoMark mark(loopbackLink_, true);
	return (MLGetNext(loopbackLink_) == MLTKFUNC);
}

bool MLExpr::contains(const char* str) const
{
	if (isString())
		return testString(str);
	if (isSymbol())
		return testSymbol(str);
	if (isFunction())
	{
		// read the arguments in one pass rather than with part(i), which skips the i-1 before it
		MLAutoMark mark(loopbackLink_, true);
		int argCount = 0;
		if (MLGetNext(loopbackLink_) != MLTKFUNC || !MLGetArgCount(loopbackLink_, &argCount))
			return false;
		MLTransferExpression(NULL, loopbackLink_); // the head
		for (int i = 1; i <= argCount; i++)
			if (MLExpr(loopbackLink_).contains(str))
				return true;
	}
	return false;
}

MLExpr MLExpr::lookupKey(const char* str) const
{
	if (!testHead("Association"))
		return MLExpr(NULL);
	// read the rules in one pass rather than with part(i), which skips the i-1 before it
	MLAutoMark mark(loopbackLink_, true);
	int argCount = 0;
	if (MLGetNext(loopbackLink_) != MLTKFUNC || !MLGetArgCount(loopbackLink_, &argCount))
		return MLExpr(NULL);
	MLTransferExpression(NULL, loopbackLink_); // the head
	for (int i = 1; i <= argCount; i++)
	{
		MLExpr rule(loopbackLink_);
		if (rule.isRule() && rule.part(1).testString(str))
			return rule.part(2);
	}
	return MLExpr(NULL);
}
