#ifndef GitLinkSuperClass_h_
#define GitLinkSuperClass_h_ 1

#include <cstdlib>
#include <cstring>

#include "MLHelper.h"


/// The error of a GitLink object: errCode_ is the name of a message (see Message.h), or NULL if there is no error,
/// and errCodeParam_ the parameter of the message, or NULL.  The object owns errCodeParam_, a malloc'd copy which is
/// only set by setError, clearError and propagateError (each frees the old one first), and otherwise freed by the
/// destructor.
class GitLinkSuperClass
{
public:
	GitLinkSuperClass() : errCode_(NULL), errCodeParam_(NULL) { };
	GitLinkSuperClass(const GitLinkSuperClass& obj) : errCode_(obj.errCode_), errCodeParam_(copyParam_(obj.errCodeParam_)) { };
	GitLinkSuperClass& operator=(const GitLinkSuperClass& obj) { propagateError(obj); return *this; };
	virtual ~GitLinkSuperClass() { free((void*)errCodeParam_); };

	/// Issues the message for the error, if any
	virtual void mlHandleError(WolframLibraryData libData, const char* functionName) const
	{
		MLHandleError(libData, functionName, errCode_, errCodeParam_);
	};

	/// Copies the error of obj
	void propagateError(const GitLinkSuperClass& obj)
	{
		if (&obj != this)
			setError(obj.errCode_, obj.errCodeParam_);
	};

	/// The name of the message for the last error, or NULL
	const char* errorCode() const { return errCode_; };

protected:
	/// Sets the error to the message code, with a copy of param (if not NULL) as its parameter
	void setError(const char* code, const char* param = NULL)
	{
		const char* newParam = copyParam_(param);
		free((void*)errCodeParam_);
		errCode_ = code;
		errCodeParam_ = newParam;
	};
	void clearError() { setError(NULL); };

private:
	const char* errCode_;
	const char* errCodeParam_;

	static const char* copyParam_(const char* param) { return (param == NULL) ? NULL : strdup(param); };
};

#endif // GitLinkSuperClass_h_
