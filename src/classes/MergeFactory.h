#ifndef MergeFactory_h_
#define MergeFactory_h_ 1

#include "GitLinkRepository.h"
#include "GitLinkCommit.h"
#include "MLExpr.h"
#include <deque>
#include <string.h>

enum MergeFactoryMergeType
{
	eMergeTypeMerge,
	eMergeTypeRebase,
	eMergeTypeCherryPick
};

class MergeFactory : public GitLinkSuperClass
{
public:
	MergeFactory(MLExpr& argv)
		: argv_(argv)
		, repo_(argv.part(1))
		, dest_(NULL)
		, resultSuccess_(false)
		, resultFailureType_(NULL)
	{ memset(&resultOid_, 0, sizeof(resultOid_)); };

	~MergeFactory()
	{ delete dest_; };

	/// this validates argv, and it can fail.
	bool initialize(MergeFactoryMergeType mergeType);

	virtual void mlHandleError(WolframLibraryData libData, const char* functionName) const;

	void write(MLINK lnk);

	void doMerge(WolframLibraryData libData);

	MLExpr handleConflicts(WolframLibraryData libData, git_index* index);

	/// While a merge is in progress (as GitMerge with "AllowCommit" -> False, or git merge --no-commit, leave
	/// it), a commit on HEAD whose only parent is HEAD is the merge commit: this makes parents HEAD and the heads
	/// being merged (MERGE_HEAD), as git commit does. It returns whether it did, in which case the merge state
	/// should be cleaned up once HEAD is on the commit. Only call it for a commit which goes on HEAD.
	static bool addMergeHeads(const GitLinkRepository& repo, GitLinkCommitDeque& parents);


private:
	const MLExpr argv_;
	const GitLinkRepository repo_;
	GitLinkCommitDeque mergeSources_;
	GitLinkCommitDeque strippedMergeSources_;
	GitLinkCommit* dest_;
	std::string commitMessage_;
	MLExpr conflictFunctions_;
	MLExpr finalFunctions_;
	MLExpr progressFunction_;
	bool allowCommit_;
	bool allowFastForward_;
	bool allowIndexChanges_;
	int mergeFlags_;

	bool resultSuccess_;
	git_oid resultOid_;
	const char* resultFailureType_;
	MLExpr resultFailureData_;

	// Builds strippedMergeSources_, which strips duplicate sources and, if fast-forwarding
	// is allowed, sources that can be fast-forwarded to other sources
	bool buildStrippedMergeSources_();

	// Whether the destination is the branch which is checked out
	bool destIsHead_() const;

	// Records a merge into HEAD which is left for the user to commit (MERGE_HEAD and MERGE_MODE)
	bool writeMergeState_(const git_oid& headOid);

	// Whether the repo's index has changes from the tree of the commit headOid, or conflicts (or can't be read)
	bool indexDiffersFromHead_(const git_oid& headOid) const;

	// Fails with "MergeNotAllowed", and a message that says which operation is in progress (GitMerge::inprogress)
	void setOperationInProgressFailure_(WolframLibraryData libData);

	bool resolveConflictsWithUserFunction_(WolframLibraryData libData, git_index* index,
		const git_index_entry* ancestor, const git_index_entry* ours, const git_index_entry* theirs);
	void putConflictData_(MLHelper& helper, const char* input, const git_index_entry* entry);
};


#endif // MergeFactory_h_
