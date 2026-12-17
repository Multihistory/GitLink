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
#include "MergeFactory.h"
#include "Message.h"
#include "RemoteConnector.h"
#include "RepoStatus.h"
#include "Signature.h"
#include "CheckoutManager.h"


std::unordered_map<std::string, SharedRepo>& ManagedRepoMap = *new std::unordered_map<std::string, SharedRepo>();

/* GitLinkRepository records why it couldn't open a repository.  Message::BadRepo means that there is no repository
   there, which is an ordinary answer for the functions that query a path.  Any other reason (e.g. a repository that
   libgit2 refuses to open because another user owns it) is reported, rather than leaving these functions to fail
   without saying why. */
static void reportOpenFailure(WolframLibraryData libData, const GitLinkRepository& repo, const char* functionName)
{
	if (!repo.isValid() && repo.errorCode() != NULL && strcmp(repo.errorCode(), Message::BadRepo) != 0)
		repo.mlHandleError(libData, functionName);
}

EXTERN_C DLLEXPORT int GitProperties(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);

	reportOpenFailure(libData, repo, "GitProperties");
	repo.writeProperties(lnk, false);

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitStatus(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);
	GitLinkRepository repo(lnk);
	MLExpr doRenames(lnk);
	MLExpr doIgnored(lnk);
	MLExpr recurseUntrackedDirs(lnk);

	RepoStatus status(repo, doRenames.asBool(), doIgnored.asBool(), recurseUntrackedDirs.asBool());

	if (status.isValid())
		status.writeStatus(lnk);
	else
	{
		// e.g., barerepo, or why the repo couldn't be opened, which the status has from the repo
		status.mlHandleError(libData, "GitStatus");
		MLPutSymbol(lnk, "$Failed");
	}
	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitRepoQ(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	reportOpenFailure(libData, repo, "GitRepoQ");
	MLPutSymbol(lnk, repo.isValid() ? "True" : "False");

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitRemoteQ(WolframLibraryData libData, MLINK lnk)
{
	bool returnValue = false;
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString remoteName(lnk);

	reportOpenFailure(libData, repo, "GitRemoteQ");
	if (repo.isValid())
	{
		git_remote* remote;

		if (git_remote_lookup(&remote, repo.repo(), remoteName) == 0)
		{
			git_remote_free(remote);
			returnValue = true;
		}
	}

	MLPutSymbol(lnk, returnValue ? "True" : "False");
	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitBranchQ(WolframLibraryData libData, MLINK lnk)
{
	bool returnValue = false;
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString branchName(lnk);

	reportOpenFailure(libData, repo, "GitBranchQ");
	if (repo.isValid())
	{
		git_reference* reference;

		if (git_branch_lookup(&reference, repo.repo(), branchName, GIT_BRANCH_LOCAL) == 0)
		{
			git_reference_free(reference);
			returnValue = true;
		}
	}

	MLPutSymbol(lnk, returnValue ? "True" : "False");
	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitOpen(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	if (repo.isValid())
		MLHelper(lnk).putRepo(repo);
	else
	{
		repo.mlHandleError(libData, "GitOpen");
		MLPutSymbol(lnk, "$Failed");
	}

	return LIBRARY_NO_ERROR;	
}

EXTERN_C DLLEXPORT int GitClose(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	if (repo.isValid())
		repo.unsetKey();
	else
		repo.mlHandleError(libData, "GitClose");
	MLPutSymbol(lnk, "Null");

	return LIBRARY_NO_ERROR;	
}

/* Before caching a newly cloned repository, closes any cached one for the same directory: the WL GitClone runs
   GitInit, which caches the repository it creates, and then deletes its .git directory before cloning into it.
   (A bare clone goes in the directory itself, so its key lacks the .git of the one GitInit created.) A call which
   is still using the stale repository keeps it until it is done. */
static void forgetStaleRepos(git_repository* newRepo)
{
	std::string key = PathString(git_repository_path(newRepo)).native();
	if (key.empty())
		return;
	const std::string separator(1, key.back());
	for (const std::string& staleKey : { key, key + ".git" + separator })
	{
		auto it = ManagedRepoMap.find(staleKey);
		if (it != ManagedRepoMap.end() && it->second.get() != newRepo)
			ManagedRepoMap.erase(it);
	}
}

EXTERN_C DLLEXPORT int GitClone(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	MLString uri(lnk);
	MLString localPath(lnk);
	MLString privateKeyFile(lnk);
	MLBoolean bare(lnk);
	MLExpr progressFunction(lnk);

	RemoteConnector connector(libData, NULL, NULL, privateKeyFile);

	git_repository* lgRepo = NULL;
	git_clone_options cloneOptions;
	git_clone_options_init(&cloneOptions, GIT_CLONE_OPTIONS_VERSION);
	cloneOptions.bare = (bool) bare;

	git_error_clear();
	bool cloned = connector.clone(&lgRepo, uri, localPath, &cloneOptions, progressFunction);
	if (libData->AbortQ())
	{
		if (cloned)
			git_repository_free(lgRepo);
		MLPutSymbol(lnk, "$Aborted");
	}
	else if (cloned)
	{
		forgetStaleRepos(lgRepo);
		GitLinkRepository repo(lgRepo, libData);
		repo.mlHandleError(libData, "GitClone");

		MLHelper helper(lnk);
		helper.putRepo(repo);
	}
	else
	{
		MLHandleError(libData, "GitClone", Message::FetchFailed, gitErrorMessage("the clone failed"));
		MLPutSymbol(lnk, "$Failed");
	}

	return LIBRARY_NO_ERROR;
}


EXTERN_C DLLEXPORT int GitFetch(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString remote(lnk);
	MLString privateKeyFile(lnk);
	MLExpr prune(lnk);
	MLExpr downloadTags(lnk);
	bool result = repo.fetch(libData, remote, privateKeyFile, prune, downloadTags);
	repo.mlHandleError(libData, "GitFetch");
	MLPutSymbol(lnk, result ? "True" : "False");
	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitInit(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	MLString repoPath(lnk);
	MLExpr workingDirPath(lnk);
	MLExpr bare(lnk);
	MLExpr description(lnk);
	MLExpr overwrite(lnk);

	git_repository* repo;
	git_repository_init_options options;

	git_repository_init_options_init(&options, GIT_REPOSITORY_INIT_OPTIONS_VERSION);

	options.flags = GIT_REPOSITORY_INIT_MKDIR | GIT_REPOSITORY_INIT_MKPATH;
	if (!overwrite.testSymbol("True"))
		options.flags |= GIT_REPOSITORY_INIT_NO_REINIT;
	if (bare.testSymbol("True"))
		options.flags |= GIT_REPOSITORY_INIT_BARE;

	// Like git init, create the directories with the permissions of the umask. (GIT_REPOSITORY_INIT_SHARED_GROUP
	// made them group-writable, which let other users of the group add hooks or replace the configuration.)
	options.mode = GIT_REPOSITORY_INIT_SHARED_UMASK;

	if (description.isString() && !description.testString(""))
		options.description = description.asString();

	if (workingDirPath.isString() && !workingDirPath.testString(""))
		options.workdir_path = workingDirPath.asString();

	git_error_clear();
	int err = git_repository_init_ext(&repo, repoPath, &options);

	// GIT_REPOSITORY_INIT_SHARED_GROUP also set receive.denyNonFastforwards, so that git push --force to a GitInit
	// repo (e.g., a bare one shared as a remote) was refused: keep that.
	git_config* config = NULL;
	if (err == 0 && (git_repository_config(&config, repo) != 0 ||
		git_config_set_bool(config, "receive.denyNonFastforwards", 1) != 0))
	{
		git_repository_free(repo);
		err = -1;
	}
	git_config_free(config);

	switch (err)
	{
		case 0:
		{
			MLHelper helper(lnk);
			helper.putRepo(GitLinkRepository(repo, libData));
			return LIBRARY_NO_ERROR;
		}
		case GIT_EEXISTS:
			MLHandleError(libData, "GitInit", Message::RepoExists, repoPath);
			break;
		default:
			MLHandleError(libData, "GitInit", Message::GitOperationFailed, gitErrorMessage("the repository could not be created"));
			break;
	}
	MLPutSymbol(lnk, "$Failed");
	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitPush(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString remote(lnk);
	MLString privateKeyFile(lnk);
	MLString branch(lnk);

	bool result = repo.push(libData, remote, privateKeyFile, branch);
	repo.mlHandleError(libData, "GitPush");
	MLPutSymbol(lnk, result ? "True" : "False");

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitSetHead(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString refName(lnk);

	bool result = repo.setHead(refName);
	repo.mlHandleError(libData, "GitSetHead");
	if (result)
		GitLinkCommit(repo, refName).write(lnk);
	else
		MLPutSymbol(lnk, "$Failed");

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitCheckoutHead(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLExpr strategy(lnk);
	MLExpr notifyFlags(lnk);

	bool result = repo.checkoutHead(libData, strategy, notifyFlags);
	repo.mlHandleError(libData, "GitCheckoutHead");
	MLPutSymbol(lnk, result ? "True" : "False");

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitCheckoutReference(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString reference(lnk);

	CheckoutManager manager(repo);
	GitTree refTree(repo, reference);

	if (manager.initCheckout(libData, reference, refTree) && manager.doCheckout(refTree))
		GitLinkCommit(repo, "HEAD").write(lnk);
	else if (libData->AbortQ())
		MLPutSymbol(lnk, "$Aborted");
	else
	{
		manager.mlHandleError(libData, "GitCheckoutReference");
		MLPutSymbol(lnk, "$Failed");
	}

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitMerge(WolframLibraryData libData, MLINK lnk)
{
	MLExpr argv(lnk);
	MergeFactory mergeFactory(argv);

	if (!mergeFactory.initialize(eMergeTypeMerge))
		mergeFactory.mlHandleError(libData, "GitMerge");
	else
		mergeFactory.doMerge(libData);

	mergeFactory.write(lnk);
	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitSignature(WolframLibraryData libData, MLINK lnk)
{
	MLExpr argv(lnk);
	Signature signature(argv);

	signature.writeAssociation(lnk);
	return LIBRARY_NO_ERROR;
}

// FIXME: Not enough error-reporting here yet
EXTERN_C DLLEXPORT int GitAddRemote(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);
	GitLinkRepository repo(lnk);
	MLString remoteName(lnk);
	MLString uri(lnk);
	git_remote* remote;
	int validName = 0;

	git_error_clear();
	if (remoteName.str() == NULL || git_remote_name_is_valid(&validName, remoteName) != 0 || !validName)
	{
		MLHandleError(libData, "GitAddRemote", Message::BadRemoteName, (remoteName.str() != NULL) ? remoteName.str() : "");
	}
	else if (!repo.isValid())
		repo.mlHandleError(libData, "GitAddRemote");
	else if (git_remote_create(&remote, repo.repo(), remoteName, uri))
		MLHandleError(libData, "GitAddRemote", Message::GitOperationFailed, gitErrorMessage("the remote could not be created"));
	else
	{
		MLHelper helper(lnk);
		repo.writeRemotes(helper);
		git_remote_free(remote);
		return LIBRARY_NO_ERROR;
	}

	MLPutSymbol(lnk, "$Failed");
	return LIBRARY_NO_ERROR;
}

// FIXME: Not enough error-reporting here yet
EXTERN_C DLLEXPORT int GitDeleteRemote(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);
	GitLinkRepository repo(lnk);
	MLString remoteName(lnk);
	git_remote* remote = NULL;

	if (!repo.isValid())
		repo.mlHandleError(libData, "GitDeleteRemote");
	else if (git_remote_delete(repo.repo(), remoteName))
		MLHandleError(libData, "GitDeleteRemote", Message::BadRemote, NULL);
	else
	{
		MLHelper helper(lnk);
		repo.writeRemotes(helper);
		git_remote_free(remote);
		return LIBRARY_NO_ERROR;
	}

	if (remote)
		git_remote_free(remote);
	MLPutSymbol(lnk, "$Failed");
	return LIBRARY_NO_ERROR;
}
