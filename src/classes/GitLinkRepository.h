/*
 *  gitLink
 *
 *  Created by John Fultz on 6/18/14.
 *  Copyright (c) 2014 Wolfram Research. All rights reserved.
 *
 */

#ifndef GitLinkRepository_h_
#define GitLinkRepository_h_ 1

#include <memory>

#include "GitLinkSuperClass.h"
#include "MLExpr.h"
 
const mint BAD_KEY = -1;

class Signature;

class GitLinkRepository : public GitLinkSuperClass
{
public:
	GitLinkRepository(const std::string& key);
	GitLinkRepository(const MLExpr& expr);
	GitLinkRepository(MLINK link)
		: GitLinkRepository(MLExpr(link))
	{ };

	/// For newly created git_repositories which don't have don't have
	/// an in-kernel instance, yet. The object (and the cache) takes ownership of repo.
	GitLinkRepository(git_repository* repo, WolframLibraryData libData);

	~GitLinkRepository();

	bool isValid() const { return repo_ != NULL; };

	std::string key() const { return key_; };
	/// Removes the repo from the cache (GitClose). It stays open until every object that uses it is gone.
	void unsetKey();

	git_repository* repo() const { return repo_; };

	/// Recreates the signature every time...but the signature is mutable in this class
	/// Note that you *must* NULL-check this, as it can fail
	const git_signature* committer() const;

	bool fetch(WolframLibraryData libData, const char* remoteName, const char* privateKeyFile, const MLExpr& prune, const MLExpr& downloadTags);

	bool push(WolframLibraryData libData, const char* remoteName, const char* privateKeyFile, const char* branch);

	/// Points HEAD to refName (a branch, or else a commit, detached). If that moves HEAD to another commit or to
	/// another branch, it cleans up a merge, cherry-pick or revert in progress, as git checkout does (see
	/// cleanupOperationState). For a checkout, so does a move from a detached HEAD to a branch at the same commit.
	bool setHead(const char* refName, bool checkout = false);

	/// Whether a merge, cherry-pick, revert, rebase or the like is in progress (git_repository_state, except for
	/// a bisect, which other commands can run in).
	bool operationInProgress() const;

	/// Removes the files that record a merge, cherry-pick or revert in progress (MERGE_HEAD, CHERRY_PICK_HEAD,
	/// MERGE_MSG, ...), as git does when a commit concludes it, or when HEAD moves to another branch or commit.
	/// Unlike git_repository_state_cleanup, it leaves rebases, bisects and sequences of cherry-picks or reverts
	/// (sequencer/) alone.
	void cleanupOperationState() const;

	/// What git reset (git's remove_branch_state) does to end a merge, cherry-pick or revert in progress: what
	/// cleanupOperationState does, and also removes MERGE_LABELS, moves an autostash that git merge --autostash left
	/// (MERGE_AUTOSTASH) to the stash list, and removes sequencer/ if the cherry-pick or revert was the last of a
	/// sequence. Rebases and bisects are left alone.
	void removeBranchState() const;

	/// Whether a file or directory (or with directory, a directory) exists at the path, which is in UTF-8 (as libgit2
	/// gives paths)
	static bool pathExists(const std::string& path, bool directory = false);

	/// Removes the directory at the path, which is in UTF-8, if it is empty (as rmdir does). Whether it did.
	static bool removeEmptyDirectory(const std::string& path);

	bool checkoutHead(WolframLibraryData libData, const MLExpr& strategy, const MLExpr& notifyFlags);

	void writeProperties(MLINK lnk, bool shortForm) const;

	void writeRemotes(MLHelper& helper) const;

	/// Gets the repo's index (to be freed with git_index_free), re-read from disk if it has changed there, e.g., by a
	/// git command: libgit2 keeps the index in memory, and using a stale one would undo the change. Returns 0, or
	/// a libgit2 error code. (GitLink writes every change it makes to the index, so none are lost.)
	int index(git_index** index) const;

	git_revwalk* revWalker() const;

	GitLinkRepository(const GitLinkRepository&) = delete;
	GitLinkRepository& operator=(const GitLinkRepository&) = delete;

private:
	// repo_ is the repository that ref_ holds: the object keeps it open as long as it exists, even if it is
	// removed from the cache meanwhile (see ManagedRepoMap).
	git_repository* repo_;
	std::shared_ptr<git_repository> ref_;
	mutable Signature* committer_;
	std::string key_;
	mutable git_revwalk* revWalker_ = NULL;

	void openCachedRepo_();
	void writeConflictList_(MLHelper& helper) const;
	void writeBranchList_(MLHelper& helper, git_branch_t flag) const;
	void writeTagList_(MLHelper& helper) const;
};

#endif // GitLinkRepository_h_
