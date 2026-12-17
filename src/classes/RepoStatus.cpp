/*
 *  gitLink
 *
 *  Created by John Fultz on 6/18/14.
 *  Copyright (c) 2014 Wolfram Research. All rights reserved.
 *
 */

#include <stdlib.h>
#include <string.h>
#include <stdio.h>

#include "mathlink.h"
#include "WolframLibrary.h"
#include "git2.h"
#include "git2/sys/errors.h"
#include "GitLinkRepository.h"

#include "Message.h"
#include "MLExpr.h"
#include "MLHelper.h"
#include "RepoInterface.h"
#include "RepoStatus.h"
#include "Signature.h"

#if WIN
#include <windows.h>
#include <shlwapi.h>
#include <codecvt>
#else
#include <sys/stat.h>
#endif

RepoStatus::RepoStatus(GitLinkRepository& repo, bool doRenames, bool includeIgnored, bool recurseUntrackedDirs,
		bool recurseIgnoredDirs, const char* pathspec)
	: isValid_(false)
	, doRenames_(doRenames)
	, includeIgnored_(includeIgnored)
	, recurseUntrackedDirs_(recurseUntrackedDirs)
	, recurseIgnoredDirs_(recurseIgnoredDirs)
	, hasPathspec_(pathspec != NULL)
	, pathspec_(pathspec != NULL ? pathspec : "")
	, repo_(repo)
{
	updateStatus();
}

void RepoStatus::updateStatus()
{
	isValid_ = false;
	clearError();
	indexStatus_.clear();
	workingTreeStatus_.clear();

	if (!repo_.isValid())
	{
		propagateError(repo_);
		return;
	}
	if (git_repository_is_bare(repo_.repo()))
	{
		setError(Message::BareRepo);
		return;
	}

	git_status_options options;
	git_status_options_init(&options, GIT_STATUS_OPTIONS_VERSION);

	options.show = GIT_STATUS_SHOW_INDEX_ONLY;
	options.flags = GIT_STATUS_OPT_INCLUDE_UNTRACKED | GIT_STATUS_OPT_EXCLUDE_SUBMODULES | GIT_STATUS_OPT_UPDATE_INDEX;
	if (doRenames_)
		options.flags |= GIT_STATUS_OPT_RENAMES_HEAD_TO_INDEX |
						GIT_STATUS_OPT_RENAMES_INDEX_TO_WORKDIR |
						GIT_STATUS_OPT_RENAMES_FROM_REWRITES;
	if (includeIgnored_)
		options.flags |= GIT_STATUS_OPT_INCLUDE_IGNORED;
	if (includeIgnored_ && recurseIgnoredDirs_)
		options.flags |= GIT_STATUS_OPT_RECURSE_IGNORED_DIRS;
	if (recurseUntrackedDirs_)
		options.flags |= GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS;
	char* pathspec = const_cast<char*>(pathspec_.c_str());
	if (hasPathspec_)
	{
		options.pathspec.strings = &pathspec;
		options.pathspec.count = 1;
	}

	// GIT_STATUS_OPT_UPDATE_INDEX makes libgit2 write refreshed stat data to the index, which fails if the
	// index can't be written (another process holds index.lock, or the repo is read-only). The refresh is only
	// an optimization, so if the status fails, try again without it.
	auto getStatus = [this, &options](FileStatusMap& statusMap)
	{
		int result = git_status_foreach_ext(repo_.repo(), &options, RepoStatus::statusCallback_, (void*)&statusMap);
		if (result != 0 && (options.flags & GIT_STATUS_OPT_UPDATE_INDEX))
		{
			statusMap.clear();
			git_error_clear();
			options.flags &= ~(unsigned int) GIT_STATUS_OPT_UPDATE_INDEX;
			result = git_status_foreach_ext(repo_.repo(), &options, RepoStatus::statusCallback_, (void*)&statusMap);
		}
		return result;
	};

	if (getStatus(indexStatus_))
	{
		setError(Message::NoIndex);
		return;
	}

	options.show = GIT_STATUS_SHOW_WORKDIR_ONLY;
	if (getStatus(workingTreeStatus_))
	{
		setError(Message::NoWorkingTree);
		return;
	}
	isValid_ = true;
}

void RepoStatus::writeStatus(MLINK lnk) const
{
	MLHelper helper(lnk);
	helper.beginFunction("Association");

	writeFiles_(helper, "New", GIT_STATUS_WT_NEW);
	writeFiles_(helper, "Modified", GIT_STATUS_WT_MODIFIED);
	writeFiles_(helper, "Deleted", GIT_STATUS_WT_DELETED);
	if (doRenames_)
		writeFiles_(helper, "Renamed", GIT_STATUS_WT_RENAMED);
	writeFiles_(helper, "TypeChange", GIT_STATUS_WT_TYPECHANGE);
	if (includeIgnored_)
		writeFiles_(helper, "Ignored", GIT_STATUS_IGNORED);
	writeFiles_(helper, "IndexNew", GIT_STATUS_INDEX_NEW);
	writeFiles_(helper, "IndexModified", GIT_STATUS_INDEX_MODIFIED);
	writeFiles_(helper, "IndexDeleted", GIT_STATUS_INDEX_DELETED);
	if (doRenames_)
		writeFiles_(helper, "IndexRenamed", GIT_STATUS_INDEX_RENAMED);
	writeFiles_(helper, "IndexTypeChange", GIT_STATUS_INDEX_TYPECHANGE);

	// Files with conflicts have only the GIT_STATUS_CONFLICTED flag, so they aren't in any of the lists above.
	// The key is only present when there are conflicts, so that the result is unchanged otherwise.
	for (const auto& entry : workingTreeStatus_)
	{
		if ((entry.second & GIT_STATUS_CONFLICTED) != 0)
		{
			writeFiles_(helper, "Conflicted", GIT_STATUS_CONFLICTED);
			break;
		}
	}

	helper.endFunction();
}

bool RepoStatus::convertFileNamesToLower(WolframLibraryData libData)
{
	// Implementation is a bit wasteful with time and memory, but the results of
	// RepoStatus are often small, so I'm valuing the compact code more here.
	FileStatusMap tmp;
	std::string lower;

	for (const auto& entry : indexStatus_)
	{
		if (!MLToLower(libData, entry.first, lower))
			return false;
		tmp.insert({lower, entry.second});
	}
	indexStatus_ = tmp;
	tmp.clear();

	for (const auto& entry : workingTreeStatus_)
	{
		if (!MLToLower(libData, entry.first, lower))
			return false;
		tmp.insert({lower, entry.second});
	}
	workingTreeStatus_ = tmp;
	return true;
}

FileNameSet RepoStatus::allFileNames()
{
	FileNameSet fileSet;
	std::string str;

	for (const auto& it : indexStatus_)
	{
		str = it.first;
		fileSet.insert(str);
	}
	for (const auto& it : workingTreeStatus_)
	{
		str = it.first;
		fileSet.insert(str);
	}

	return fileSet;
}

bool RepoStatus::fileChanged(const std::string& filePath)
{
	auto hasChanges = [this](const std::string& path)
	{
		return indexStatus_.count(path) != 0 || workingTreeStatus_.count(path) != 0;
	};
	// The paths in a directory are next to each other in the (sorted) maps.
	auto hasChangesIn = [](const FileStatusMap& statusMap, const std::string& directory)
	{
		const auto it = statusMap.lower_bound(directory);
		return it != statusMap.end() && it->first.compare(0, directory.size(), directory) == 0;
	};

	if (hasChanges(filePath))
		return true;

	// filePath is a directory in the index or the working tree, with changes in it (or it's an untracked directory,
	// which is listed as "dir/" unless the status recursed into it).
	const std::string directory = filePath + "/";
	if (hasChangesIn(indexStatus_, directory) || hasChangesIn(workingTreeStatus_, directory))
		return true;

	for (size_t pos = filePath.find('/'); pos != std::string::npos; pos = filePath.find('/', pos + 1))
	{
		// A changed file (e.g., an untracked or new one) where filePath needs a directory
		const std::string parent = filePath.substr(0, pos);
		if (hasChanges(parent))
			return true;
		// filePath is in an untracked directory which the status didn't recurse into, so it's untracked, too, if it
		// exists. There are no other changes in the directory to look at.
		if (workingTreeStatus_.count(parent + "/"))
			return untrackedPathExists_(filePath, pos + 1);
	}
	return false;
}

// Whether something exists at path (if onlyNonDirectories, something which isn't a directory). Symbolic links
// aren't followed.
static bool pathExists(const std::string& path, bool onlyNonDirectories)
{
#if WIN
	int length = MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, NULL, 0);
	if (length <= 0)
		return false;
	std::wstring widePath(length, L'\0');
	MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, &widePath[0], length);
	widePath.resize(length - 1);
	// A path of MAX_PATH characters or more (which libgit2 checks out if core.longpaths is set) is only found in the
	// \\?\ form, which takes backslashes only. path is absolute, as libgit2 gives it: C:/... or //server/share/...
	if (widePath.size() >= MAX_PATH && widePath.compare(0, 4, L"\\\\?\\") != 0)
	{
		for (auto& c : widePath)
			if (c == L'/')
				c = L'\\';
		if (widePath.compare(0, 2, L"\\\\") == 0)
			widePath = L"\\\\?\\UNC\\" + widePath.substr(2);
		else if (widePath.size() >= 3 && widePath[1] == L':' && widePath[2] == L'\\')
			widePath = L"\\\\?\\" + widePath;
	}
	DWORD attributes = GetFileAttributesW(widePath.c_str());
	if (attributes == INVALID_FILE_ATTRIBUTES)
		return false;
	return !onlyNonDirectories || (attributes & FILE_ATTRIBUTE_DIRECTORY) == 0 ||
		(attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
#else
	struct stat info;
	if (lstat(path.c_str(), &info) != 0)
		return false;
	return !onlyNonDirectories || !S_ISDIR(info.st_mode);
#endif
}

// Whether something exists in the working tree at filePath, or a file at one of its parent directories below the
// first untrackedDirLength characters (an untracked directory)
bool RepoStatus::untrackedPathExists_(const std::string& filePath, size_t untrackedDirLength) const
{
	const char* workdir = git_repository_workdir(repo_.repo());
	if (workdir == NULL)
		return false;
	const std::string root(workdir);

	for (size_t pos = filePath.find('/', untrackedDirLength); pos != std::string::npos; pos = filePath.find('/', pos + 1))
	{
		if (pathExists(root + filePath.substr(0, pos), true))
			return true;
	}
	return pathExists(root + filePath, false);
}

void RepoStatus::writeFiles_(MLHelper& helper, const char* keyName, git_status_t status) const
{
	const bool isIndexStatus = (status == GIT_STATUS_INDEX_NEW ||
		status == GIT_STATUS_INDEX_MODIFIED ||
		status == GIT_STATUS_INDEX_DELETED ||
		status == GIT_STATUS_INDEX_RENAMED ||
		status == GIT_STATUS_INDEX_TYPECHANGE);
	const FileStatusMap& statusList = isIndexStatus ? indexStatus_ : workingTreeStatus_;

	helper.putRule(keyName);
	helper.beginList();

	for (const auto& entry : statusList)
	{
		if ((entry.second & status) != 0)
			helper.putString(PathString(entry.first));
	}

	helper.endList();
}

int RepoStatus::statusCallback_(const char* path, unsigned int status_flags, void* payload)
{
	FileStatusMap* statusList = (FileStatusMap*) payload;
	statusList->insert({path, status_flags});
	return 0;
}

std::deque<std::string> FileNameSet::getPathSpecMatches(const PathString& spec)
{
	std::deque<std::string> matches;
	const char* specCstr = spec.git().c_str();
	const git_strarray specArray { const_cast<char**>(&specCstr), 1 };
	git_pathspec* pathspec = NULL;

	if (git_pathspec_new(&pathspec, &specArray) != 0)
		return matches;

	for (const auto& it : *this)
		if (git_pathspec_matches_path(pathspec, 0, it.c_str()))
			matches.push_back(it);

	git_pathspec_free(pathspec);
	return matches;
}
