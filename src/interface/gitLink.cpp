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

#include <sstream>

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
	git_libgit2_shutdown();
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
	double versionNumber = minor;
	while (versionNumber > 1) versionNumber /= 10.;
	versionNumber += major;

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

	git_buf buf = GIT_BUF_INIT_CONST(NULL, 0);
	git_libgit2_opts(GIT_OPT_GET_SEARCH_PATH, GIT_CONFIG_LEVEL_SYSTEM, &buf);
	helper.putRule("SystemConfigSearchPath", buf.ptr);
	git_buf_free(&buf);

	buf = GIT_BUF_INIT_CONST(NULL, 0);
	git_libgit2_opts(GIT_OPT_GET_SEARCH_PATH, GIT_CONFIG_LEVEL_GLOBAL, &buf);
	helper.putRule("GlobalConfigSearchPath", buf.ptr);
	git_buf_free(&buf);

	buf = GIT_BUF_INIT_CONST(NULL, 0);
	git_libgit2_opts(GIT_OPT_GET_SEARCH_PATH, GIT_CONFIG_LEVEL_XDG, &buf);
	helper.putRule("XdgConfigSearchPath", buf.ptr);
	git_buf_free(&buf);

	git_libgit2_opts(GIT_OPT_GET_CACHED_MEMORY, &size, &size2);
	helper.putRule("MemoryCacheInUse"); helper.putMint(size);
	helper.putRule("MemoryCacheLimit"); helper.putMint(size2);

	buf = GIT_BUF_INIT_CONST(NULL, 0);
	git_libgit2_opts(GIT_OPT_GET_TEMPLATE_PATH, &buf);
	helper.putRule("DefaultTemplatePath", buf.ptr);
	git_buf_free(&buf);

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

