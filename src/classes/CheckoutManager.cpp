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

#include "CheckoutManager.h"
#include "GitLinkCommit.h"
#include "RepoStatus.h"

#include "Message.h"
#include "MLExpr.h"
#include "MLHelper.h"
#include "RepoStatus.h"

#if MAC || WIN
static const char noCaseFolding[] = "a file name could not be converted to lower case";
#endif

CheckoutManager::CheckoutManager(GitLinkRepository& repo)
	: repo_(repo)
{

}

bool CheckoutManager::initCheckout(WolframLibraryData libData, const char* ref, const GitTree& refTree)
{
	refChangedFiles_.clear();
	ref_ = "";

	if (!repo_.isValid())
	{
		propagateError(repo_);
		return false;
	}

	GitTree headTree(repo_, "HEAD");
	RepoStatus status(repo_, false);

	// The checkout is forced, so it must not go ahead unless every changed path has been compared with the status,
	// e.g., if the user aborts while the file names are compared.
#if MAC || WIN // case-insensitive file systems
	if (!status.convertFileNamesToLower(libData))
	{
		setError(Message::CheckoutFailed, noCaseFolding);
		return false;
	}
#endif // MAC || WIN

	if (!headTree.isValid())
	{
		propagateError(headTree);
		return false;
	}
	if (!refTree.isValid())
	{
		propagateError(refTree);
		return false;
	}
	if (!status.isValid())
	{
		propagateError(status);
		return false;
	}

	// If a tree can't be read (e.g., an object is missing), the files to check out aren't known, so fail rather than
	// checking out some of them and moving HEAD.
	git_error_clear();
	if (!headTree.getDiffPaths(refTree, refChangedFiles_))
	{
		setError(Message::CheckoutFailed, gitErrorMessage("a tree could not be read"));
		return false;
	}
	ref_ = ref;

	for (const auto& file : refChangedFiles_)
	{
		std::string decasedfile = file;
#if MAC || WIN // case-insensitive file systems
		if (!MLToLower(libData, file, decasedfile))
		{
			setError(Message::CheckoutFailed, noCaseFolding);
			return false;
		}
#endif // MAC || WIN
		if (status.fileChanged(decasedfile))
		{
			setError(Message::CheckoutConflict);
			return false;
		}
	}

	// The user aborted, e.g., while the status was computed
	if (libData->AbortQ())
		return false;

	return true;
}

bool CheckoutManager::doCheckout(const GitTree& refTree)
{
	git_checkout_options options;
	git_checkout_options_init(&options, GIT_CHECKOUT_OPTIONS_VERSION);
	git_error_clear();

	options.checkout_strategy = GIT_CHECKOUT_FORCE | GIT_CHECKOUT_DISABLE_PATHSPEC_MATCH;
	populatePaths_(&options.paths);

	if (options.paths.count == 0)
	{
		// the tree we're checking out hasn't changed, so don't touch the working tree
	}
	else if (git_checkout_tree(repo_.repo(), refTree, &options))
	{
		freePaths_(&options.paths);
		setError(Message::CheckoutFailed, gitErrorMessage("the files could not be checked out"));
		return false;
	}

	if (!repo_.setHead(ref_.c_str(), true))
	{
		// e.g., if .git/HEAD.lock exists. Restore the files of HEAD that were checked out above, and report the
		// failure. With no paths, git_checkout_tree would force the whole working tree back to HEAD, losing any
		// uncommitted changes.
		if (options.paths.count > 0)
			git_checkout_tree(repo_.repo(), GitTree(repo_, "HEAD"), &options);
		propagateError(repo_);
		freePaths_(&options.paths);
		return false;
	}

	freePaths_(&options.paths);

	return true;
}

void CheckoutManager::populatePaths_(git_strarray* strarray) const
{
	strarray->strings = (char **) malloc (sizeof(char *) * refChangedFiles_.size());
	strarray->count = refChangedFiles_.size();

	int i = 0;
	for (const auto& file : refChangedFiles_)
		strarray->strings[i++] = (char*) file.c_str();
}

void CheckoutManager::freePaths_(git_strarray* strarray) const
{
	// populatePaths_ allocates strings even if there are no paths
	free((void*)strarray->strings);
	strarray->strings = NULL;
	strarray->count = 0;
}
