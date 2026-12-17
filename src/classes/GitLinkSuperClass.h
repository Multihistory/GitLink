#ifndef GitLinkSuperClass_h_
#define GitLinkSuperClass_h_ 1

#include <cstdlib>
#include <cstring>

#include "MLHelper.h"


/// errCode_ is a message name (see Message.h), and errCodeParam_, if not NULL, a malloc'd (strdup'd) parameter for
/// the message, which this class frees.
class GitLinkSuperClass
{
public:
	GitLinkSuperClass() : errCode_(NULL), errCodeParam_(NULL) { };
	GitLinkSuperClass(const GitLinkSuperClass& obj) : errCode_(obj.errCode_), errCodeParam_(copyParam_(obj.errCodeParam_)) { };
	GitLinkSuperClass& operator=(const GitLinkSuperClass& obj) { propagateError(obj); return *this; };
	virtual ~GitLinkSuperClass() { free((void*)errCodeParam_); };

	virtual void mlHandleError(WolframLibraryData libData, const char* functionName) const
	{
		MLHandleError(libData, functionName, errCode_, errCodeParam_);
		free((void*)errCodeParam_);
		errCodeParam_ = NULL;
	};

	void propagateError(const GitLinkSuperClass& obj)
	{
		if (&obj == this)
			return;
		const char* param = copyParam_(obj.errCodeParam_);
		free((void*)errCodeParam_);
		errCode_ = obj.errCode_;
		errCodeParam_ = param;
	};

	/// The name of the message for the last error, or NULL
	const char* errorCode() const { return errCode_; };

protected:
	const char* errCode_;
	mutable const char* errCodeParam_;

private:
	static const char* copyParam_(const char* param) { return (param == NULL) ? NULL : strdup(param); };
};

#endif // GitLinkSuperClass_h_
