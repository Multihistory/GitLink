#ifndef CheckoutManager_h_
#define CheckoutManager_h_ 1

#include "GitTree.h"

class CheckoutManager : public GitLinkSuperClass
{
public:
	CheckoutManager(GitLinkRepository& repo);

	bool initCheckout(WolframLibraryData libData, const char* ref, const GitTree& refTree);
	bool doCheckout(const GitTree& refTree);

	/// If the repo is invalid, the repo issues its own error (e.g., General::notowner with its path).
	void mlHandleError(WolframLibraryData libData, const char* functionName) const override;

private:
	PathSet refChangedFiles_;
	std::string ref_;
	GitLinkRepository& repo_;

	void populatePaths_(git_strarray* strarray) const;
	void freePaths_(git_strarray* strarray) const;

};

#endif // CheckoutManager_h_
