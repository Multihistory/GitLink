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
#include "MLExpr.h"
#include "MLHelper.h"
#include "RepoInterface.h"
#include "WindowsPaths.h"

#include <sstream>
#include <string>

#if defined(__linux__)
#include <cstdlib>
#include <unistd.h>
#endif


/* The LibraryLink version GitLink needs. A kernel refuses to load a library that reports a newer version than its
   own, so report the oldest one with everything GitLink uses (MathLink functions and AbortQ, available since the
   first version), rather than WolframLibraryVersion of the headers it was built with. Version 4 is that of
   Mathematica 11.2. */
static const mint GitLinkLibraryVersion = WolframLibraryVersion < 4 ? WolframLibraryVersion : 4;

/* Return the version of Library Link */
EXTERN_C DLLEXPORT mint WolframLibrary_getVersion()
{
	return GitLinkLibraryVersion;
}

#if defined(__linux__)
/* GitLink is linked with its own OpenSSL, which looks for the trusted certificates in /etc/ssl. Distributions keep
   them in different places, so also add the first certificate bundle found (as Go does), unless the user chose one
   with SSL_CERT_FILE or SSL_CERT_DIR. */
static void addSystemCertificateLocations()
{
	if (std::getenv("SSL_CERT_FILE") != NULL || std::getenv("SSL_CERT_DIR") != NULL)
		return;

	static const char* const bundles[] = {
		"/etc/ssl/certs/ca-certificates.crt",                // Debian, Ubuntu, Gentoo, Arch
		"/etc/pki/tls/certs/ca-bundle.crt",                  // Fedora, RHEL 6
		"/etc/ssl/ca-bundle.pem",                            // openSUSE
		"/etc/pki/tls/cacert.pem",                           // OpenELEC
		"/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem", // CentOS, RHEL 7+
		"/etc/ssl/cert.pem",                                 // Alpine
	};
	for (const char* bundle : bundles)
	{
		if (access(bundle, R_OK) == 0)
		{
			git_libgit2_opts(GIT_OPT_SET_SSL_CERT_LOCATIONS, bundle, NULL);
			return;
		}
	}
}
#endif

/* Initialize Library */
EXTERN_C DLLEXPORT int WolframLibrary_initialize(WolframLibraryData libData)
{
	if (git_libgit2_init() < 0)
		return LIBRARY_FUNCTION_ERROR;
#if defined(__linux__)
	addSystemCertificateLocations();
#endif
	return LIBRARY_NO_ERROR;
}

/* Uninitialize Library */
EXTERN_C DLLEXPORT void WolframLibrary_uninitialize(WolframLibraryData libData)
{
	// Close the cached repositories while libgit2 is still initialized (their pack files are mapped through it),
	// rather than leaking them, with their open files, and leaving dangling ones for a reinitialized library.
	ManagedRepoMap.clear();
	git_libgit2_shutdown();
}

/* Puts the path that git_libgit2_opts() returned in buf, or $Failed if it failed (err != 0), and disposes of buf. */
static void putOptionPath(MLHelper& helper, const char* key, int err, git_buf* buf)
{
	helper.putRule(key, (err == 0) ? buf->ptr : (const char*)NULL);
	git_buf_dispose(buf);
}

EXTERN_C DLLEXPORT int GitLibraryInformation(WolframLibraryData libData, MLINK lnk)
{
	MLExpr dummy(lnk);
	MLHelper helper(lnk);

	helper.beginFunction("Association");

	// Versioning
	int major, minor, rev;
	git_libgit2_version(&major, &minor, &rev);
	std::ostringstream verString;
	verString << major << "." << minor << "." << rev;
	// major.minor with two digits for the minor version (as libgit2 0.28 gave 0.28), so that later versions give
	// larger numbers: 1.9 is 1.09 and 1.10 is 1.10.
	double versionNumber = major + minor / 100.;

	helper.putRule("VersionString", verString.str());
	helper.putRule("VersionNumber", versionNumber);
	helper.putRule("ReleaseNumber"); helper.putMint(rev);

	// Features
	int features = git_libgit2_features();
	helper.putRule("Features");
	helper.beginList();
	if ((features & GIT_FEATURE_THREADS) != 0)
		helper.putString("Threads");
	if ((features & GIT_FEATURE_HTTPS) != 0)
		helper.putString("Https");
	if ((features & GIT_FEATURE_SSH) != 0)
		helper.putString("Ssh");
	helper.endList();

	// Options
	size_t size, size2;
	git_libgit2_opts(GIT_OPT_GET_MWINDOW_SIZE, &size);
	helper.putRule("MemoryMapWindowSizeLimit"); helper.putMint(size);

	git_libgit2_opts(GIT_OPT_GET_MWINDOW_MAPPED_LIMIT, &size);
	helper.putRule("MemoryMapTotalLimit"); helper.putMint(size);

	git_buf buf = GIT_BUF_INIT;
	putOptionPath(helper, "SystemConfigSearchPath",
		git_libgit2_opts(GIT_OPT_GET_SEARCH_PATH, GIT_CONFIG_LEVEL_SYSTEM, &buf), &buf);
	putOptionPath(helper, "GlobalConfigSearchPath",
		git_libgit2_opts(GIT_OPT_GET_SEARCH_PATH, GIT_CONFIG_LEVEL_GLOBAL, &buf), &buf);
	putOptionPath(helper, "XdgConfigSearchPath",
		git_libgit2_opts(GIT_OPT_GET_SEARCH_PATH, GIT_CONFIG_LEVEL_XDG, &buf), &buf);

	git_libgit2_opts(GIT_OPT_GET_CACHED_MEMORY, &size, &size2);
	helper.putRule("MemoryCacheInUse"); helper.putMint(size);
	helper.putRule("MemoryCacheLimit"); helper.putMint(size2);

	putOptionPath(helper, "DefaultTemplatePath", git_libgit2_opts(GIT_OPT_GET_TEMPLATE_PATH, &buf), &buf);

#if DEBUG
	const char* debugBuild = "True";
#else
	const char* debugBuild = "False";
#endif
	helper.putRule("DebugBuild");
	helper.putSymbol(debugBuild);

	helper.endFunction();

	return LIBRARY_NO_ERROR;
}

/* The path with its 8.3 short names expanded, on Windows (see LongPathName), and the path itself elsewhere, or $Failed
   if the argument isn't a string. */
EXTERN_C DLLEXPORT int GitLongPathName(WolframLibraryData libData, MLINK lnk)
{
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);
	MLString path(lnk);

	if (path.str() == NULL)
		MLPutSymbol(lnk, "$Failed");
	else
	{
		const std::string longPath = LongPathName(std::string(path.str(), path.length()));
		MLPutGitString(lnk, longPath.c_str(), longPath.size());
	}
	return LIBRARY_NO_ERROR;
}
