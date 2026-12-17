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
#include "RepoInterface.h"
#include "GitLinkRepository.h"
#include "GitBlob.h"
#include "Message.h"
#include <climits>
#include <string>


EXTERN_C DLLEXPORT int GitReadBlob(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	MLString format(lnk);
	GitBlob blob(lnk);
	MLExpr pathNameHint(lnk); // to be implemented

	if (blob.isValid() && git_blob_rawsize(blob) > (git_object_size_t)INT_MAX)
	{
		// A string can't have more bytes than that (see MLHelper::putBlobByteString)
		std::string size = std::to_string((unsigned long long)git_blob_rawsize(blob));
		MLHandleError(libData, "GitReadBlob", Message::BlobTooLarge, git_oid_tostr_s(blob.oid()), size.c_str());
		MLPutSymbol(lnk, "$Failed");
	}
	else if (blob.isValid())
		blob.writeContents(lnk, format);
	else
	{
		blob.mlHandleError(libData, "GitReadBlob");
		MLPutSymbol(lnk, "$Failed");
	}

	return LIBRARY_NO_ERROR;
}

EXTERN_C DLLEXPORT int GitWriteBlob(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);
	GitLinkRepository repo(lnk);
	MLString format(lnk);
	MLExpr pathNameHint(lnk); // to be implemented
	GitBlob blob(repo, lnk, format);

	if (blob.isValid())
		blob.write(lnk);
	else
	{
		blob.mlHandleError(libData, "GitWriteBlob");
		MLPutSymbol(lnk, "$Failed");
	}
	return LIBRARY_NO_ERROR;
}
