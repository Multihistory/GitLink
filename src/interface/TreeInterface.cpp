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
#include "GitLinkRepository.h"
#include "GitTree.h"
#include "Message.h"
#include <climits>

// The message of the last libgit2 error, or fallback if the last failure didn't come from libgit2
static const char* gitErrorMessage(const char* fallback)
{
	const git_error* error = git_error_last();
	return (error != NULL && error->klass != GIT_ERROR_NONE && error->message != NULL) ? error->message : fallback;
}

EXTERN_C DLLEXPORT int GitExpandTree(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitTree tree(lnk);
	MLExpr depth(lnk);
	int depthInt = 1;

	if (depth.isInteger())
	{
		mint depthMint = depth.asMint();
		depthInt = (depthMint > INT_MAX) ? INT_MAX : ((depthMint < 0) ? 0 : (int) depthMint);
	}
	else if (depth.testSymbol("Infinity") || depth.testHead("DirectedInfinity"))
		depthInt = INT_MAX;

	git_error_clear();
	if (!tree.isValid())
	{
		tree.mlHandleError(libData, "GitExpandTree");
		MLPutSymbol(lnk, "$Failed");
	}
	else if (!tree.writeContents(lnk, depthInt))
	{
		MLHandleError(libData, "GitExpandTree", Message::GitOperationFailed, gitErrorMessage("a subtree could not be read"));
		MLPutSymbol(lnk, "$Failed");
	}

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitWriteTree(WolframLibraryData libData, MLINK lnk)
{
	bool success = false;
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);
	MLExpr treeArgs(lnk);

	git_treebuilder* builder = NULL;
	std::string repoKey;
	bool argsFailed = false;
	git_error_clear();
	for (int i = 1; i <= treeArgs.length(); i++)
	{
		MLExpr arg = treeArgs.part(i);
		MLExpr object = arg.lookupKey("Object");
		MLExpr name = arg.lookupKey("Name");
		MLExpr filemode = arg.lookupKey("FileMode");
		git_filemode_t resolvedFileMode = GIT_FILEMODE_UNREADABLE;

		if (filemode.isInteger())
			resolvedFileMode = (git_filemode_t) filemode.asInt();
		else if (filemode.isString())
		{
			if (strcmp(filemode.asString(), "Tree") == 0)
				resolvedFileMode = GIT_FILEMODE_TREE;
			else if (strcmp(filemode.asString(), "Blob") == 0)
				resolvedFileMode = GIT_FILEMODE_BLOB;
			else if (strcmp(filemode.asString(), "BlobExecutable") == 0)
				resolvedFileMode = GIT_FILEMODE_BLOB_EXECUTABLE;
			else if (strcmp(filemode.asString(), "Link") == 0)
				resolvedFileMode = GIT_FILEMODE_LINK;
			else if (strcmp(filemode.asString(), "Commit") == 0) // a submodule, as given by GitExpandTree
				resolvedFileMode = GIT_FILEMODE_COMMIT;
		}

		argsFailed = true;
		if (!object.testHead("GitObject") || !name.isString() || resolvedFileMode == GIT_FILEMODE_UNREADABLE ||
			object.length() != 2 || !object.part(1).isString() || !object.part(2).testHead("GitRepo"))
		{
			MLHandleError(libData, "GitWriteTree", Message::BadTreeEntry);
			break;
		}
		GitLinkRepository repo(object.part(2));
		if (repoKey.empty())
			repoKey = repo.key();
		if (repo.key() != repoKey || !repo.isValid())
		{
			MLHandleError(libData, "GitWriteTree", Message::InconsistentRepos);
			break;
		}
		if (builder == NULL && git_treebuilder_new(&builder, repo.repo(), NULL))
		{
			MLHandleError(libData, "GitWriteTree", Message::GitOperationFailed, gitErrorMessage("the tree could not be created"));
			break;
		}
		if (git_treebuilder_insert(NULL, builder, name.asString(), object.asOid(), resolvedFileMode))
		{
			MLHandleError(libData, "GitWriteTree", Message::GitOperationFailed, gitErrorMessage("the tree entry could not be added"));
			break;
		}
		argsFailed = false;
	}

	// Two entries with the same name give fewer entries than arguments.
	if (builder != NULL && !argsFailed && git_treebuilder_entrycount(builder) != treeArgs.length())
		MLHandleError(libData, "GitWriteTree", Message::BadTreeEntry);
	else if (builder != NULL && !argsFailed)
	{
		git_oid writtenTree;
		if (git_treebuilder_write(&writtenTree, builder) == 0)
		{
			MLHelper helper(lnk);
			helper.putGitObject(writtenTree, GitLinkRepository(repoKey));
			success = true;
		}
		else
			MLHandleError(libData, "GitWriteTree", Message::GitOperationFailed, gitErrorMessage("the tree could not be written"));
	}

	if (!success)
		MLPutSymbol(lnk, "$Failed");
	if (builder)
		git_treebuilder_free(builder);
	return LIBRARY_NO_ERROR;
}


EXTERN_C DLLEXPORT int GitDiffTrees(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitTree tree1(lnk);
	GitTree tree2(lnk);

	MLHelper helper(lnk);
	PathSet changedFiles;
	git_error_clear();
	if (tree1.isValid() && tree2.isValid() && tree1.getDiffPaths(tree2, changedFiles))
	{
		helper.beginList();
		for (const auto& path : changedFiles)
			helper.putString(path);
		helper.endList();
	}
	else
	{
		if (tree1.isValid() && tree2.isValid())
			MLHandleError(libData, "GitDiffTrees", Message::GitOperationFailed, gitErrorMessage("a subtree could not be read"));
		tree1.mlHandleError(libData, "GitDiffTrees");
		tree2.mlHandleError(libData, "GitDiffTrees");
		helper.putSymbol("$Failed");
	}

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitIndexTree(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);

	// No messages: GitCommit calls this for every commit, also when it doesn't need the tree (and reports its own
	// errors when it does).
	git_index* index = NULL;
	if (repo.isValid() && git_repository_index(&index, repo.repo()) == 0)
	{
		{
			GitTree indexTree(repo, index);
			indexTree.write(lnk);
		}
		git_index_free(index);
	}
	else
		MLPutSymbol(lnk, "$Failed");

	return LIBRARY_NO_ERROR;
}
