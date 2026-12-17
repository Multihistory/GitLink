/*
 *  gitLink
 *
 *  Created by John Fultz on 6/18/14.
 *  Copyright (c) 2014 Wolfram Research. All rights reserved.
 *
 */

#include <stdlib.h>
#include <unordered_map>

#include "mathlink.h"
#include "WolframLibrary.h"
#include "git2.h"
#include "git2/sys/errors.h"
#include "GitLinkRepository.h"
#include "GitLinkCommit.h"
#include "GitBlob.h"

#include "Message.h"
#include "MLHelper.h"

// The message of the last libgit2 error, or fallback if the last failure didn't come from libgit2
static const char* gitErrorMessage(const char* fallback)
{
	const git_error* error = git_error_last();
	return (error != NULL && error->klass != GIT_ERROR_NONE && error->message != NULL) ? error->message : fallback;
}

GitBlob::GitBlob(const MLExpr& expr)
	: repo_(expr)
{
	MLExpr e = expr;

	if (e.testHead("GitObject") && e.length() == 2 && e.part(1).isString())
		e = e.part(1);
	if (!repo_.isValid())
		propagateError(repo_);
	else if (e.isString())
	{
		const char* sha = e.asString();
		if (git_oid_fromstr(&oid_, sha) != 0)
			errCode_ = Message::BadSHA;
		else if (git_blob_lookup(&blob_, repo_.repo(), &oid_) != 0)
			errCode_ = Message::NoBlob;
	}
}

GitBlob::GitBlob(const GitLinkRepository& repo, MLINK lnk, const char* format)
	: repo_(repo.key())
{
	// Always read the data from the link, even if it can't be used, so that the link stays in sync.
	MLExpr data(lnk);
	bool utf = (strcmp(format, "UTF8String") == 0);

	if (!repo.isValid())
	{
		propagateError(repo);
		return;
	}
	if (!utf && strcmp(format, "ByteString") != 0)
	{
		errCode_ = Message::BadFormat;
		errCodeParam_ = strdup(format);
		return;
	}
	// e.g., $Failed from a failed ExportString (MLGetByteString would give the symbol's name)
	if (!data.isString())
	{
		errCode_ = Message::InvalidArguments;
		return;
	}

	MLINK dataLink = data.putToLoopbackLink();
	const unsigned char* bytes = NULL;
	int len = 0, unused;
	if (!(utf ? MLGetUTF8String(dataLink, &bytes, &len, &unused) : MLGetByteString(dataLink, &bytes, &len, 0)))
		errCode_ = Message::InvalidArguments;
	else
	{
		git_error_clear();
		if (git_blob_create_from_buffer(&oid_, repo.repo(), bytes, len) != 0 ||
			git_blob_lookup(&blob_, repo.repo(), &oid_) != 0)
		{
			errCode_ = Message::GitOperationFailed;
			errCodeParam_ = strdup(gitErrorMessage("the blob could not be written"));
		}

		if (utf)
			MLReleaseUTF8String(dataLink, bytes, len);
		else
			MLReleaseByteString(dataLink, bytes, len);
	}
	MLClose(dataLink);
}

GitBlob::~GitBlob()
{
	if (blob_)
		git_blob_free(blob_);
}

void GitBlob::write(MLINK lnk) const
{
	MLHelper helper(lnk);
	if (blob_ != NULL)
		helper.putGitObject(oid_, repo_);
	else
		helper.putSymbol("$Failed");
}

void GitBlob::writeContents(MLINK lnk, const char* format) const
{
	MLHelper helper(lnk);
	if (blob_ == NULL)
		helper.putSymbol("$Failed");
	else if (strcmp(format, "UTF8String") == 0)
		helper.putBlobUTF8String(blob_);
	else if (strcmp(format, "ByteString") == 0)
		helper.putBlobByteString(blob_);
	else
		helper.putSymbol("$Failed");
}

