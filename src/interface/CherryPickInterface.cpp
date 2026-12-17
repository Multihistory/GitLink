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
#include "GitLinkRepository.h"
#include "GitLinkCommit.h"
#include "GitLinkCommitRange.h"
#include "Message.h"
#include "GitTree.h"
#include "Signature.h"


EXTERN_C DLLEXPORT int GitCherryPick(WolframLibraryData libData, MLINK lnk)
{
	bool success = false;
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	GitLinkCommit commit(repo, lnk);

	if (!commit.isValid())
		commit.mlHandleError(libData, "GitCherryPick");
	else
	{
		git_cherrypick_options opts;
		git_cherrypick_options_init(&opts, GIT_CHERRYPICK_OPTIONS_VERSION);
		git_error_clear();
		success = (git_cherrypick(repo.repo(), commit.commit(), &opts) == 0);
		if (!success)
			MLHandleError(libData, "GitCherryPick", Message::GitOperationFailed, git_error_last()->message);
	}
	MLPutSymbol(lnk, success ? "True" : "False");

	return LIBRARY_NO_ERROR;
}


EXTERN_C DLLEXPORT int GitCherryPickCommit(WolframLibraryData libData, MLINK lnk)
{
	bool success = false;
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	GitLinkCommit pickedCommit(repo, lnk);
	GitLinkCommit parentCommit(repo, lnk);
	MLString branch(lnk);

	if (!pickedCommit.isValid())
		pickedCommit.mlHandleError(libData, "GitCherryPick");
	else if (!parentCommit.isValid())
		parentCommit.mlHandleError(libData, "GitCherryPick");
	else if (pickedCommit.parentCount() != 1)
		MLHandleError(libData, "GitCherryPick", Message::InvalidSource);
	else if (branch.str() == NULL) // not a string
		MLHandleError(libData, "GitCherryPick", Message::InvalidArguments);
	else
	{
		git_merge_options opts;
		git_index* index = NULL;
		int pickErr;

		git_merge_options_init(&opts, GIT_MERGE_OPTIONS_VERSION);
		opts.flags = (git_merge_flag_t) (opts.flags | GIT_MERGE_FAIL_ON_CONFLICT);
		git_error_clear();
		pickErr = git_cherrypick_commit(&index, repo.repo(), pickedCommit.commit(), parentCommit.commit(), 0, &opts);

		if (pickErr)
			MLHandleError(libData, "GitCherryPick", Message::GitOperationFailed, git_error_last()->message);
		else
		{
			GitTree tree(repo, index);
			GitLinkCommit newCommit(repo, tree, parentCommit, pickedCommit.author(), NULL, pickedCommit.message());
			if (newCommit.isValid())
			{
				// Update the branch before returning the commit, so that a failure can be reported.
				// git_branch_create refuses to move the branch which is checked out.
				git_reference* ref = NULL;
				git_error_clear();
				if (strcmp(branch, "None") == 0 || git_branch_create(&ref, repo.repo(), branch, newCommit.commit(), true) == 0)
				{
					newCommit.write(lnk);
					success = true;
				}
				else
					MLHandleError(libData, "GitCherryPick", Message::GitOperationFailed, git_error_last()->message);
				git_reference_free(ref);
			}
			else
				newCommit.mlHandleError(libData, "GitCherryPick");
		}
		git_index_free(index);
	}
	if (!success)
		MLPutSymbol(lnk, "$Failed");

	return LIBRARY_NO_ERROR;
}
