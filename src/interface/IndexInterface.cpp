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
#include "GitTree.h"
#include "Message.h"
#include "RepoStatus.h"
#include "Signature.h"


EXTERN_C DLLEXPORT int GitAddRemovePath(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString pathArg(lnk);
	MLString command(lnk);
	MLExpr force(lnk);

	// MLString gives NULL for an argument which isn't a string (e.g., $Failed from ExpandFileName), which neither
	// PathString nor strcmp can take.
	const bool stringArgs = (pathArg.str() != NULL && command.str() != NULL);
	PathString path(stringArgs ? pathArg.str() : "");
	const bool isAdd = stringArgs && (strcmp(command, "GitAdd") == 0);
	const bool isReset = stringArgs && (strcmp(command, "GitReset") == 0);

	// the paths which were added or reset
	std::deque<std::string> changedFilenames;

	if (!repo.isValid())
		repo.mlHandleError(libData, command);
	else if (!isAdd && !isReset)
		MLHandleError(libData, command, Message::InvalidArguments);
	else
	{
		// Recurse into untracked directories (and, with "Force", ignored ones), so that adding a new directory adds
		// the files in it (libgit2 can't add a directory itself). Only the paths matching path are candidates, so
		// limit the status to them, which keeps it from walking every ignored directory.
		RepoStatus status(repo, false, force.asBool(), true, true, path.git().c_str());
		const GitTree tree(repo, "HEAD");
		git_index* index = NULL;

		if (!status.isValid())
			status.mlHandleError(libData, command);
		// Without a HEAD tree, a reset removes the files from the index, which is only right if HEAD is unborn.
		else if (isReset && !tree.isValid() && git_repository_head_unborn(repo.repo()) != 1)
			tree.mlHandleError(libData, command);
		else if (repo.index(&index) != 0)
			MLHandleError(libData, command, Message::NoIndex);
		else
		{
			std::deque<std::string> actualFilenames = status.allFileNames().getPathSpecMatches(path);
			int firstError = 0;
			std::string firstErrorMessage;

			for (const auto& it : actualFilenames)
			{
				// A directory the status didn't recurse into (e.g., a nested repo) isn't a path libgit2 can add.
				if (!it.empty() && it.back() == '/')
					continue;

				int result;
				git_error_clear();
				if (isAdd)
				{
					result = git_index_add_bypath(index, it.c_str());
					if (result == GIT_ENOTFOUND)
					{
						git_error_clear();
						result = git_index_remove_bypath(index, it.c_str());
					}
				}
				else
					result = tree.resetIndexToTreeEntry(index, it.c_str());

				if (result == 0)
					changedFilenames.push_back(it);
				else if (firstError == 0)
				{
					firstError = result;
					firstErrorMessage = gitErrorMessage(("the index entry for \"" + it + "\" could not be updated").c_str());
				}
			}

			// Write the paths which were changed, even if others failed, so that the result matches the index file.
			// Otherwise, don't leave changes in the repo's cached index which weren't written.
			bool discardChanges = (firstError != 0);
			if (!changedFilenames.empty())
			{
				git_error_clear();
				discardChanges = (git_index_write(index) != 0);
				if (discardChanges)
				{
					MLHandleError(libData, command, Message::CantWriteIndex, gitErrorMessage(NULL));
					changedFilenames.clear();
				}
			}
			if (discardChanges)
				git_index_read(index, true);

			if (firstError != 0)
				MLHandleError(libData, command, Message::GitOperationFailed, firstErrorMessage.c_str());
			git_index_free(index);
		}
	}

	MLHelper helper(lnk);
	helper.beginList();
	for (const auto& it : changedFilenames)
		helper.putString(PathString(it));
	helper.endList();
	return LIBRARY_NO_ERROR;
}
