/*
 *  gitLink
 *
 *  Created by John Fultz on 6/18/14.
 *  Copyright (c) 2014 Wolfram Research. All rights reserved.
 *
 */

#ifndef RepoInterface_h_
#define RepoInterface_h_ 1

#include <memory>
#include <string>
#include <unordered_map>

/// A git_repository which is freed when the last of its holders lets it go.
typedef std::shared_ptr<git_repository> SharedRepo;

/// The repositories GitLink has open, by the path of their git directory. GitClose (and the like) only removes a
/// repository from the map: a library call that is still using it (e.g., a GitMerge whose conflict function runs
/// GitClose on the same repo) holds a reference to it, so that it is only freed once that call is done with it.
/// WolframLibrary_uninitialize empties the map; it isn't destroyed when the process exits, so that no repository is
/// freed after libgit2 (or the loader, on Windows) can no longer deal with it.
extern std::unordered_map<std::string, SharedRepo>& ManagedRepoMap;

#endif // RepoInterface_h_
