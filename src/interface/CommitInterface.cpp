/*
 *  gitLink
 *
 *  Created by John Fultz on 6/18/14.
 *  Copyright (c) 2014 Wolfram Research. All rights reserved.
 *
 */

#include "mathlink.h"
#include "WolframLibrary.h"
#include "git2.h"
#include "git2/sys/errors.h"
#include "RepoInterface.h"
#include "CommitInterface.h"
#include "GitLinkRepository.h"
#include "GitLinkCommit.h"
#include "GitLinkCommitRange.h"
#include "GitTree.h"
#include "MergeFactory.h"
#include "Message.h"
#include "Signature.h"


EXTERN_C DLLEXPORT int GitCommitQ(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	GitLinkCommit commit(repo, lnk);

	MLPutSymbol(lnk, commit.isValid() ? "True" : "False");

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitSHA(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	GitLinkCommit commit(repo, lnk);

	commit.writeSHA(lnk);

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitCommitProperties(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	GitLinkCommit commit(repo, lnk);

	commit.writeProperties(lnk);

	return LIBRARY_NO_ERROR;
}

/// GitCommit[repo, message, tree, parents, author, committer, onHead] creates a commit. onHead says whether the
/// commit is to go on HEAD (GitCommit in GitLink.wl moves HEAD, or its branch, to it): only then does it conclude a
/// merge in progress, and get the merged heads (MERGE_HEAD) as parents. It doesn't end the merge, cherry-pick or
/// revert in progress, which only HEAD's move to the commit does (see GitCleanupOperationState).
EXTERN_C DLLEXPORT int GitCommit(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);
	GitLinkRepository repo(lnk);
	MLString message(lnk);
	GitTree tree(lnk);
	MLExpr parentsExpr(lnk);
	MLExpr authorExpr(lnk);
	MLExpr committerExpr(lnk);
	MLExpr onHeadExpr(lnk);

	if (!repo.isValid())
	{
		repo.mlHandleError(libData, "GitCommit");
		MLPutSymbol(lnk, "$Failed");
		return LIBRARY_NO_ERROR;
	}

	// Automatic signatures are the default identity of the repo. A signature given explicitly must be
	// valid: it is not replaced by the default identity.
	Signature author(repo, authorExpr);
	Signature committer(repo, committerExpr);
	const char* badSignatureOption = NULL;
	if (!author.isValid() && !Signature::isDefaultSpec(authorExpr))
		badSignatureOption = "AuthorSignature";
	else if (!committer.isValid() && !Signature::isDefaultSpec(committerExpr))
		badSignatureOption = "CommitterSignature";
	if (badSignatureOption)
	{
		MLHandleError(libData, "GitCommit", Message::BadSignature, badSignatureOption);
		MLPutSymbol(lnk, "$Failed");
		return LIBRARY_NO_ERROR;
	}

	GitLinkCommitDeque parents(repo, parentsExpr);
	if (!parents.isValid())
	{
		parents.mlHandleError(libData, "GitCommit");
		MLPutSymbol(lnk, "$Failed");
	}
	else
	{
		if (onHeadExpr.testSymbol("True"))
			MergeFactory::addMergeHeads(repo, parents);
		GitLinkCommit commit(repo, tree, parents, author, committer, message);
		if (!commit.isValid())
			commit.mlHandleError(libData, "GitCommit");
		commit.write(lnk);
	}

	return LIBRARY_NO_ERROR;
}

/// Removes the files that record a merge, cherry-pick or revert in progress (MERGE_HEAD, CHERRY_PICK_HEAD,
/// MERGE_MSG, ...), as git commit does when its commit concludes it. GitCommit in GitLink.wl calls it once it has
/// moved HEAD's branch to such a commit; when it moves HEAD itself, GitLinkRepository::setHead removes them. They
/// stay if the commit doesn't go on HEAD, so that, e.g., git cherry-pick --continue still works.
EXTERN_C DLLEXPORT int GitCleanupOperationState(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);
	GitLinkRepository repo(lnk);

	if (!repo.isValid())
	{
		repo.mlHandleError(libData, "GitCommit");
		MLPutSymbol(lnk, "$Failed");
	}
	else
	{
		repo.cleanupOperationState();
		MLPutSymbol(lnk, "Null");
	}
	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitRange(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLExpr lengthOnly(lnk);
	GitLinkCommitRange range(repo);

	range.buildRange(lnk, argCount - 2);
	range.writeRange(lnk, lengthOnly.testSymbol("True"));

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitMergeBase(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	std::vector<GitLinkCommit> commits;
	argCount--;
	while (argCount-- > 0)
		commits.push_back(GitLinkCommit(repo, lnk));

	for (const auto& commit : commits)
	{
		if (!commit.isValid())
		{
			commit.mlHandleError(libData, "GitMergeBase");
			MLPutSymbol(lnk, "$Failed");
			return LIBRARY_NO_ERROR;
		}
	}

	std::vector<git_oid> oidArray(commits.size());
	for (size_t i = 0; i < commits.size(); i++)
		git_oid_cpy(&oidArray[i], commits[i].oid());

	// A common ancestor of all of the commits. (git_merge_base_many finds one of the first commit and a merge of
	// the others, as git merge-base A B C does, which needn't be an ancestor of all of them.) For two commits,
	// they're the same.
	git_oid result;
	int err = (commits.size() > 2) ?
		git_merge_base_octopus(&result, repo.repo(), commits.size(), oidArray.data()) :
		git_merge_base_many(&result, repo.repo(), commits.size(), oidArray.data());
	if (err == 0)
		GitLinkCommit(repo, &result).write(lnk);
	else
		MLPutSymbol(lnk, "None");

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitAheadBehind(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLExpr commit1Expr(lnk);
	MLExpr commit2Expr(lnk);

	GitLinkCommit commit1(repo, commit1Expr);
	GitLinkCommit commit2(repo, commit2Expr);

	size_t ahead, behind;

	const char* error = NULL;
	const char* param = NULL;
	git_error_clear();
	if (!repo.isValid())
		error = Message::BadRepo;
	else if (!commit1.isValid() || !commit2.isValid())
		error = Message::BadCommitish;
	else if (git_graph_ahead_behind(&ahead, &behind, repo.repo(), commit1.oid(), commit2.oid()) != 0)
	{
		error = Message::GitOperationFailed;
		param = git_error_last()->message;
	}

	if (error)
	{
		MLHandleError(libData, "GitAheadBehind", error, param);
		MLPutSymbol(lnk, "$Failed");
	}
	else
	{
		MLPutFunction(lnk, "List", 2);
		MLPutInteger64(lnk, (mlint64) ahead);
		MLPutInteger64(lnk, (mlint64) behind);
	}

	return LIBRARY_NO_ERROR;
}

