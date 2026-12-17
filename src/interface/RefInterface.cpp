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
#include "Message.h"
#include "Signature.h"

// The message of the last libgit2 error, or fallback if the last failure didn't come from libgit2
static const char* gitErrorMessage(const char* fallback)
{
	const git_error* error = git_error_last();
	return (error != NULL && error->klass != GIT_ERROR_NONE && error->message != NULL) ? error->message : fallback;
}

EXTERN_C DLLEXPORT int GitCreateBranch(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString branchName(lnk);
	GitLinkCommit commit(repo, lnk);
	MLExpr forceIt(lnk);

	if (commit.createBranch(branchName, forceIt.testSymbol("True")))
		MLPutSymbol(lnk, "True");
	else
	{
		commit.mlHandleError(libData, "GitCreateBranch");
		MLPutSymbol(lnk, "False");
	}

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitDeleteBranch(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString branchName(lnk);
	MLExpr forceIt(lnk);
	MLExpr remoteBranch(lnk);
	git_reference* branchRef = NULL;
	const char* err = NULL;

	// FIXME: force is unimplemented
	git_error_clear();
	if (!repo.isValid())
		err = Message::BadRepo;
	else if (git_branch_lookup(&branchRef, repo.repo(), branchName, remoteBranch.asBool() ? GIT_BRANCH_REMOTE : GIT_BRANCH_LOCAL) != 0)
		err = remoteBranch.asBool() ? Message::NoRemoteBranch : Message::NoLocalBranch;
	else if (git_branch_delete(branchRef))
		err = Message::GitOperationFailed;

	if (branchRef)
		git_reference_free(branchRef);

	if (err)
		MLHandleError(libData, "GitDeleteBranch", err, (err == Message::GitOperationFailed) ? gitErrorMessage("the branch could not be deleted") : branchName.str());

	MLPutSymbol(lnk, (err == NULL) ? "Null" : "$Failed");

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitMoveBranch(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString branchName(lnk);
	GitLinkCommit dest(repo, lnk);
	MLExpr sourceExpr(lnk);
	GitLinkCommit source(repo, sourceExpr);
	git_reference* branchRef = NULL;
	std::string fullRefName("refs/heads/");

	fullRefName += branchName;

	git_error_clear();
	if (!repo.isValid())
	{
		MLHandleError(libData, "GitMoveBranch", Message::BadRepo);
		MLPutSymbol(lnk, "False");
	}
	else if (git_branch_lookup(&branchRef, repo.repo(), branchName, GIT_BRANCH_LOCAL) != 0)
	{
		MLHandleError(libData, "GitMoveBranch", Message::NoLocalBranch, branchName);
		MLPutSymbol(lnk, "False");
	}
	// A source which was given but can't be resolved must not turn the move into an unconditional one.
	else if (!dest.isValid() || (!sourceExpr.testSymbol("None") && !source.isValid()))
	{
		git_reference_free(branchRef);
		MLHandleError(libData, "GitMoveBranch", Message::BadCommitish);
		MLPutSymbol(lnk, "False");
	}
	else
	{
		int result;
		git_reference_free(branchRef);
		git_error_clear();
		if (source.isValid())
			result = git_reference_create_matching(&branchRef, repo.repo(), fullRefName.c_str(),
							dest.oid(), true, source.oid(), "GitLink: move branch");
		else
			result = git_reference_create(&branchRef, repo.repo(), fullRefName.c_str(),
							dest.oid(), true, "GitLink: move branch");

		if (result == 0)
		{
			git_reference_free(branchRef);
			MLPutSymbol(lnk, "True");
		}
		else
		{
			MLHandleError(libData, "GitMoveBranch", Message::GitOperationFailed, gitErrorMessage("the branch could not be moved"));
			MLPutSymbol(lnk, "False");
		}
	}

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitUpstreamBranch(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString branchName(lnk);

	git_reference* branchRef = NULL;
	git_reference* upstreamBranchRef = NULL;
	const char* err = NULL;

	if (!repo.isValid())
		err = Message::BadRepo;
	else if (git_branch_lookup(&branchRef, repo.repo(), branchName, GIT_BRANCH_LOCAL) != 0)
		err = Message::NoLocalBranch;

	if (err)
	{
		MLHandleError(libData, "GitUpstreamBranch", err, branchName);
		MLPutSymbol(lnk, "$Failed");
		return LIBRARY_NO_ERROR;
	}

	int result = git_branch_upstream(&upstreamBranchRef, branchRef);
	if (result == GIT_ENOTFOUND)
		MLPutSymbol(lnk, "None");
	else if (result == 0)
	{
		const char* upstreamBranchName;
		git_branch_name(&upstreamBranchName, upstreamBranchRef);
		MLPutUTF8String(lnk, (const unsigned char*) upstreamBranchName, (int) strlen(upstreamBranchName));
	}
	else
	{
		MLHandleError(libData, "GitUpstreamBranch", Message::UpstreamFailed, branchName);
		MLPutSymbol(lnk, "$Failed");
	}

	if (upstreamBranchRef)
		git_reference_free(upstreamBranchRef);
	if (branchRef)
		git_reference_free(branchRef);

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitSetUpstreamBranch(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString branchName(lnk);
	MLString upstreamBranch(lnk);

	git_reference* branchRef = NULL;
	const char* err = NULL;

	if (!repo.isValid())
		err = Message::BadRepo;
	else if (git_branch_lookup(&branchRef, repo.repo(), branchName, GIT_BRANCH_LOCAL) != 0)
		err = Message::NoLocalBranch;
	else if (git_branch_set_upstream(branchRef, upstreamBranch) != 0)
		err = Message::SetUpstreamFailed;

	if (branchRef)
		git_reference_free(branchRef);

	MLHandleError(libData, "GitSetUpstreamBranch", err, branchName, upstreamBranch);
	MLPutSymbol(lnk, (err == NULL) ? "True" : "False");

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitCreateTag(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	// Clear any error left by an earlier call, so that only this call's errors are reported
	// (e.g., the reason why the target couldn't be resolved).
	git_error_clear();

	GitLinkRepository repo(lnk);
	MLString tagName(lnk);
	GitLinkCommit commit(repo, lnk);
	MLExpr logMessage(lnk);
	MLExpr forceIt(lnk);
	MLExpr signatureExpr(lnk);
	bool force = forceIt.testSymbol("True");
	git_oid oid;
	bool success = false;
	const char* err = Message::GitOperationFailed;
	std::string errParam;

	if (!repo.isValid())
		err = Message::BadRepo;
	else if (!commit.isValid() && git_oid_is_zero(commit.oid()))
		errParam = gitErrorMessage("the tag target could not be found");
	else if (!commit.isValid() && !logMessage.isString())
		errParam = "a lightweight tag must point to a commit; give a message to create an annotated tag";
	else if (!logMessage.isString())
	{
		git_error_clear();
		success = !git_tag_create_lightweight(&oid, repo.repo(), tagName, commit.object(), force);
		if (!success)
			errParam = gitErrorMessage("the tag could not be created");
	}
	else
	{
		Signature signature(repo, signatureExpr);
		git_object* obj = NULL;

		git_error_clear();
		if ((const git_signature*) signature == NULL)
		{
			if (signatureExpr.testSymbol("Automatic") || signatureExpr.testSymbol("None") ||
					(signatureExpr.isList() && signatureExpr.length() == 0))
				err = Message::NoDefaultUserName;
			else
				errParam = "the signature is invalid";
		}
		else if ((commit.object() != NULL) ? git_object_dup(&obj, commit.object()) != 0 :
					git_object_lookup(&obj, repo.repo(), commit.oid(), GIT_OBJECT_ANY) != 0)
			errParam = gitErrorMessage("the tag target could not be found");
		else
		{
			success = !git_tag_create(&oid, repo.repo(), tagName, obj, signature, logMessage.asString(), force);
			if (!success)
				errParam = gitErrorMessage("the tag could not be created");
		}
		if (obj)
			git_object_free(obj);
	}

	if (!success)
		MLHandleError(libData, "GitCreateTag", err, errParam.empty() ? NULL : errParam.c_str());

	MLHelper helper(lnk);
	if (success)
		helper.putGitObject(oid, repo);
	else
		helper.putSymbol("$Failed");

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitDeleteTag(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString tagName(lnk);
	const char* err = NULL;

	// FIXME: force is unimplemented
	git_error_clear();
	if (!repo.isValid())
		err = Message::BadRepo;
	else if (git_tag_delete(repo.repo(), tagName))
		err = Message::GitOperationFailed;

	if (err)
		MLHandleError(libData, "GitDeleteTag", err, (err == Message::GitOperationFailed) ? gitErrorMessage("the tag could not be deleted") : NULL);

	MLPutSymbol(lnk, (err == NULL) ? "Null" : "$Failed");

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitType(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString sha(lnk);
	git_oid oid;
	git_object* object;
	git_object_t otype = GIT_OBJECT_INVALID;

	if (repo.isValid() && !git_oid_fromstr(&oid, sha) && !git_object_lookup(&object, repo.repo(), &oid, GIT_OBJECT_ANY))
	{
		otype = git_object_type(object);
		git_object_free(object);
	}

	if (strcmp(OtypeToString(otype), "None") == 0)
		MLPutSymbol(lnk, "None");
	else
		MLPutString(lnk, OtypeToString(otype));
	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int ToGitObject(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString name(lnk);

	GitLinkCommit commit(repo, name);
	git_oid oid;
	git_object* object = NULL;

	if (!repo.isValid())
		MLPutSymbol(lnk, "$Failed");
	else if (commit.isValid())
		commit.write(lnk);
	else
	{
		object = (git_object*) commit.tag();
		// a tree or blob, which revparse already resolved (e.g., from a short SHA or "HEAD:file")
		if (object == NULL && !git_oid_is_zero(commit.oid()))
			git_object_lookup(&object, repo.repo(), commit.oid(), GIT_OBJECT_ANY);
		if (object == NULL && !git_oid_fromstrp(&oid, name))
			git_object_lookup(&object, repo.repo(), &oid, GIT_OBJECT_ANY);
		if (object != NULL)
		{
			char sha[GIT_OID_SHA1_HEXSIZE+1];
			MLHelper helper(lnk);
			git_oid_tostr(sha, GIT_OID_SHA1_HEXSIZE + 1, git_object_id(object));
			helper.beginFunction("GitObject");
			helper.putString(sha);
			helper.putRepo(repo);
			if (object != (git_object*) commit.tag())
				git_object_free(object);
		}
		else
			MLPutSymbol(lnk, "$Failed");
	}

	return LIBRARY_NO_ERROR;
}
