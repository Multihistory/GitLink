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

#include "GitLinkCommit.h"
#include "Message.h"
#include "MLExpr.h"
#include "MLHelper.h"
#include "RepoInterface.h"
#include "RemoteConnector.h"
#include "Signature.h"

#include <fstream>
#include <iterator>

#if WIN
#include <shlwapi.h>
#include <codecvt>
#include <direct.h>
#include <filesystem>
#else
#include <ftw.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

// The name of the message General::notowner
static const char* NotOwnerMessage = "notowner";

GitLinkRepository::GitLinkRepository(const MLExpr& expr)
	: repo_(NULL)
	, committer_(NULL)
	, key_()
{
	MLExpr e = expr;

	// simple case...we got passed a string which is a candidate key
	if (e.isString())
		key_ = e.asString();
	// Otherwise, we have to dig inside of a GitObject or GitRepo.
	if (e.testHead("GitObject") && e.length() == 2)
		e = e.part(2);
	if (e.testHead("GitRepo") && e.length() == 1)
		e = e.part(1);
	if (e.testHead("Association") && e.length() > 0)
	{
		for (int i = 1; i <= e.length(); i++)
			if (e.part(i).isRule() && e.part(i, 1).isString() && e.part(i, 2).isString())
			{
				if (strcmp(e.part(i, 1).asString(), "GitDirectory") == 0)
					key_ = e.part(i, 2).asString();
			}
	}

	openCachedRepo_();
	if (!isValid() && errorCode() == NULL)
		setError(Message::BadRepo);
}

GitLinkRepository::GitLinkRepository(const std::string& key)
	: repo_()
	, committer_(NULL)
	, key_(key)
{
	openCachedRepo_();
	if (!isValid() && errorCode() == NULL)
		setError(Message::BadRepo);
}

GitLinkRepository::GitLinkRepository(git_repository* repo, WolframLibraryData libData)
	: repo_(repo)
	, committer_(NULL)
	, key_(PathString(git_repository_path(repo)).native())
{
	// e.g., GitClone first runs GitInit in the directory, then deletes that repo and clones into it. The cache
	// lets go of the old repo, which is freed once nothing uses it anymore.
	auto it = ManagedRepoMap.find(key_);
	if (it != ManagedRepoMap.end() && it->second.get() == repo_)
		ref_ = it->second;
	else
	{
		ref_ = SharedRepo(repo_, git_repository_free);
		ManagedRepoMap[key_] = ref_;
	}
	if (!isValid())
		setError(Message::BadRepo);
}


GitLinkRepository::~GitLinkRepository()
{
	// before ref_ lets go of the repo
	if (revWalker_)
		git_revwalk_free(revWalker_);
	delete committer_;
}

void GitLinkRepository::unsetKey()
{
	ManagedRepoMap.erase(key_);
	key_ = std::string();
}

const git_signature* GitLinkRepository::committer() const
{
	if (repo_ == NULL)
		return NULL;
	delete committer_;

	// recreating the signature every time assures correct commit times
	// and deals with the very rare cases where the repo's default committer changes
	committer_ = new Signature(*this);
	return *committer_;
}

void GitLinkRepository::openCachedRepo_()
{
	if (key_.empty())
		return;
	auto it = ManagedRepoMap.find(key_);
	int err = 0;
	if (it != ManagedRepoMap.end())
		ref_ = it->second;
	else if ((err = git_repository_open(&repo_, key_.c_str())) == 0)
	{
		key_ = PathString(git_repository_path(repo_)).native();
		it = ManagedRepoMap.find(key_);
		if (it != ManagedRepoMap.end())
		{
			git_repository_free(repo_);
			ref_ = it->second;
		}
		else
		{
			ref_ = SharedRepo(repo_, git_repository_free);
			ManagedRepoMap[key_] = ref_;
		}
	}
	else
	{
		// libgit2 refuses to open repos owned by another user, unless git's safe.directory setting allows them
		if (err == GIT_EOWNER)
			setError(NotOwnerMessage, key_.c_str());
		git_repository_free(repo_);
		key_ = std::string();
	}
	repo_ = ref_.get();
}

bool GitLinkRepository::fetch(WolframLibraryData libData, const char* remoteName, const char* privateKeyFile, const MLExpr& prune, const MLExpr& downloadTags)
{
	if (!isValid())
	{
		// keep the reason the constructor found, if any
		if (errorCode() == NULL)
			setError(Message::BadRepo);
		return false;
	}

	clearError();
	git_error_clear();

	RemoteConnector connector(libData, repo_, remoteName, privateKeyFile);
	if (!connector.isValidRemote())
		setError(Message::BadRemote);
	else if (!connector.fetch())
	{
		setError(Message::RemoteConnectionFailed, git_error_last()->message);
	}
	if (errorCode())
		return false;
	
	git_fetch_options opts = GIT_FETCH_OPTIONS_INIT;
	opts.callbacks = connector.callbacks();
	opts.proxy_opts = connector.proxyOptions();

	if (prune.asBool())
		opts.prune = GIT_FETCH_PRUNE;
	else if (prune.testSymbol("Automatic"))
		opts.prune = GIT_FETCH_PRUNE_UNSPECIFIED;
	else
		opts.prune = GIT_FETCH_NO_PRUNE;

	// There is a fourth case here, GIT_REMOTE_DOWNLOAD_TAGS_AUTO, but it's pointless to support it
	// unless/until we specify fetching refspecs.
	if (downloadTags.testSymbol("None"))
		opts.download_tags = GIT_REMOTE_DOWNLOAD_TAGS_NONE;
	else if (downloadTags.testSymbol("All"))
		opts.download_tags = GIT_REMOTE_DOWNLOAD_TAGS_ALL;
	else
		opts.download_tags = GIT_REMOTE_DOWNLOAD_TAGS_UNSPECIFIED;

	if (git_remote_download(connector.remote(), NULL, &opts))
	{
		setError(Message::DownloadFailed, git_error_last()->message);
	}

	git_remote_disconnect(connector.remote());
	if (errorCode())
		return false;

	if (git_remote_update_tips(connector.remote(), &connector.callbacks(), GIT_REMOTE_UPDATE_FETCHHEAD, opts.download_tags, "Wolfram GitLink: fetch"))
	{
		setError(Message::UpdateTipsFailed, git_error_last()->message);
		return false;
	}

	// Only git_remote_fetch prunes by itself, not git_remote_download and git_remote_update_tips. Automatic
	// follows git's remote.<name>.prune and fetch.prune settings.
	bool doPrune = opts.prune == GIT_FETCH_PRUNE ||
		(opts.prune == GIT_FETCH_PRUNE_UNSPECIFIED && git_remote_prune_refs(connector.remote()));
	if (doPrune && git_remote_prune(connector.remote(), &connector.callbacks()) < 0)
	{
		setError(Message::GitOperationFailed, git_error_last()->message);
		return false;
	}

	return (errorCode() == NULL);
}

bool GitLinkRepository::push(WolframLibraryData libData, const char* remoteName, const char* privateKeyFile, const char* branchName)
{
	if (!isValid())
	{
		// keep the reason the constructor found, if any
		if (errorCode() == NULL)
			setError(Message::BadRepo);
		return false;
	}

	clearError();
	git_error_clear();

	RemoteConnector connector(libData, repo_, remoteName, privateKeyFile);
	if (!connector.isValidRemote())
		setError(Message::BadRemote);
	else if (!connector.push())
	{
		setError(Message::RemoteConnectionFailed, git_error_last()->message);
	}

	if (errorCode())
		return false;

	git_push_options opts = GIT_PUSH_OPTIONS_INIT;
	opts.callbacks = connector.callbacks();
	opts.proxy_opts = connector.proxyOptions();
	char* refspec = const_cast<char*>(branchName);
	git_strarray specs = { &refspec, 1 };

	// git_remote_push() is implemented as connect/upload/update_tips/disconnect.  Calling
	// git_remote_push would have simplified the code, but I have some special handling of
	// git_remote_connect() in the RemoteConnector class.  So breaking out the explicit steps here
	// so we don't effectively dupe the call to git_remote_connect(). Also, gets us slightly more
	// granular error-handling.
	if (git_remote_upload(connector.remote(), &specs, &opts))
	{
		setError(Message::UploadFailed, git_error_last()->message);
	}
	else
	{
		// The remote reports the references it refused to update (e.g., because a hook declined them)
		// only to the push_update_reference callback, and git_remote_upload still succeeds.
		// git_remote_update_tips updates the remote-tracking branches of the references it did update.
		bool tipsUpdated = git_remote_update_tips(connector.remote(), &connector.callbacks(), GIT_REMOTE_UPDATE_FETCHHEAD, GIT_REMOTE_DOWNLOAD_TAGS_UNSPECIFIED, "GitLink: push") == 0;
		if (!connector.pushRejection().empty())
		{
			setError(Message::RefNotPushed, connector.pushRejection().c_str());
		}
		else if (!tipsUpdated)
		{
			setError(Message::UpdateTipsFailed, git_error_last()->message);
		}
	}

	git_remote_disconnect(connector.remote());

	return (errorCode() == NULL);
}

namespace
{
	/// Where HEAD points: the commit (unless HEAD is unborn), and the branch (unless HEAD is detached)
	struct HeadPosition
	{
		bool hasCommit = false;
		git_oid commit;
		std::string branch;

		explicit HeadPosition(git_repository* repo)
		{
			git_reference* head = NULL;
			if (git_reference_lookup(&head, repo, "HEAD") == 0)
			{
				if (git_reference_type(head) == GIT_REFERENCE_SYMBOLIC && git_reference_symbolic_target(head) != NULL)
					branch = git_reference_symbolic_target(head);
				git_reference_free(head);
			}
			hasCommit = (git_reference_name_to_id(&commit, repo, "HEAD") == 0);
			git_error_clear();
		}

		bool sameCommit(const HeadPosition& other) const
		{
			return hasCommit == other.hasCommit && (!hasCommit || git_oid_equal(&commit, &other.commit));
		}

		/// Whether moving HEAD from here to other ends a merge (or the like) in progress.
		///
		/// A checkout (GitCheckoutReference) ends it, as git checkout does, unless HEAD stays at the same commit,
		/// detached or on the same branch: GitMerge and GitCommit detach HEAD at the commit of its branch, to move
		/// the branch, and GitMerge with "AllowCommit" -> False does that after it has started a merge.
		///
		/// Moving HEAD alone (GitSetHead) ends it when HEAD moves to another commit, or from one branch to another:
		/// GitMerge and GitCommit move HEAD back from the detached commit to the branch with it.
		bool endsOperation(const HeadPosition& other, bool checkout) const
		{
			if (!sameCommit(other))
				return true;
			if (checkout)
				return !other.branch.empty() && branch != other.branch;
			return !branch.empty() && !other.branch.empty() && branch != other.branch;
		}
	};
}

bool GitLinkRepository::operationInProgress() const
{
	if (!isValid())
		return false;
	int state = git_repository_state(repo_);
	return state != GIT_REPOSITORY_STATE_NONE && state != GIT_REPOSITORY_STATE_BISECT;
}

void GitLinkRepository::cleanupOperationState() const
{
	// what git's remove_branch_state removes (except that git also removes sequencer/ after the last commit of a
	// sequence)
	static const char* stateFiles[] = { "MERGE_HEAD", "MERGE_MODE", "MERGE_MSG", "MERGE_RR", "AUTO_MERGE",
		"SQUASH_MSG", "CHERRY_PICK_HEAD", "REVERT_HEAD" };

	if (!isValid())
		return;
	for (const char* name : stateFiles)
	{
		std::string path = std::string(git_repository_path(repo_)) + name;
#if WIN
		// the path is UTF-8, which remove doesn't take on Windows
		_wremove(std::filesystem::u8path(path).c_str());
#else
		remove(path.c_str());
#endif
	}
}

bool GitLinkRepository::pathExists(const std::string& path, bool directory)
{
#if WIN
	// the C library doesn't take UTF-8 paths on Windows
	std::error_code err;
	return directory ? std::filesystem::is_directory(std::filesystem::u8path(path), err) :
		std::filesystem::exists(std::filesystem::u8path(path), err);
#else
	struct stat info;
	return stat(path.c_str(), &info) == 0 && (!directory || S_ISDIR(info.st_mode));
#endif
}

bool GitLinkRepository::removeEmptyDirectory(const std::string& path)
{
#if WIN
	// the C library doesn't take UTF-8 paths on Windows
	return _wrmdir(std::filesystem::u8path(path).c_str()) == 0;
#else
	return rmdir(path.c_str()) == 0;
#endif
}

namespace
{
	// Files and directories in the git directory, whose paths are UTF-8, which the C library doesn't take on Windows.

	/// Whether the file can be read, and if so, its contents in contents
	bool readFile(const std::string& path, std::string& contents)
	{
#if WIN
		std::ifstream stream(std::filesystem::u8path(path), std::ios::binary);
#else
		std::ifstream stream(path, std::ios::binary);
#endif
		if (!stream)
			return false;
		contents.assign(std::istreambuf_iterator<char>(stream), std::istreambuf_iterator<char>());
		return true;
	}

#if !WIN
	int removeTreeEntry(const char* path, const struct stat* info, int type, struct FTW* ftw)
	{
		return remove(path);
	}
#endif

	void removeDirectory(const std::string& path)
	{
#if WIN
		std::error_code err;
		std::filesystem::remove_all(std::filesystem::u8path(path), err);
#else
		// the directory's contents first, and symbolic links themselves
		nftw(path.c_str(), removeTreeEntry, 16, FTW_DEPTH | FTW_PHYS);
#endif
	}
}

void GitLinkRepository::removeBranchState() const
{
	if (!isValid())
		return;
	const std::string gitDirectory = git_repository_path(repo_);

	// As git's sequencer_post_commit_cleanup: a cherry-pick or revert run by git cherry-pick or git revert with several
	// commits keeps its list of commits to do in sequencer/todo, whose first line is the commit in progress. Once that
	// is the last one, the sequence is over. (A rebase keeps its list elsewhere, and is left alone.)
	bool endsSequence = false;
	std::string todo;
	if ((pathExists(gitDirectory + "CHERRY_PICK_HEAD") || pathExists(gitDirectory + "REVERT_HEAD")) &&
		readFile(gitDirectory + "sequencer/todo", todo))
	{
		size_t endOfLine = todo.find('\n');
		endsSequence = (endOfLine == std::string::npos || endOfLine + 1 == todo.size());
	}

	// As git's save_autostash_ref: the changes that git merge --autostash put aside are kept in the stash list
	// (as git stash store does), rather than lost.
	git_reference* autostash = NULL;
	if (git_reference_lookup(&autostash, repo_, "MERGE_AUTOSTASH") == 0 &&
		git_reference_type(autostash) == GIT_REFERENCE_DIRECT)
	{
		git_reference* stash = NULL;
		if (git_reference_ensure_log(repo_, "refs/stash") == 0 &&
			git_reference_create(&stash, repo_, "refs/stash", git_reference_target(autostash), true, "autostash") == 0)
		{
			git_reference_delete(autostash);
		}
		git_reference_free(stash);
	}
	git_reference_free(autostash);
	git_error_clear();

	cleanupOperationState();
	const std::string labels = gitDirectory + "MERGE_LABELS";
#if WIN
	_wremove(std::filesystem::u8path(labels).c_str());
#else
	remove(labels.c_str());
#endif
	if (endsSequence)
		removeDirectory(gitDirectory + "sequencer");
}

bool GitLinkRepository::setHead(const char* refName, bool checkout)
{
	git_reference* reference = NULL;
	if (!isValid())
	{
		// keep the reason the constructor found, if any
		if (errorCode() == NULL)
			setError(Message::BadRepo);
		return false;
	}
	clearError();
	git_error_clear();
	const HeadPosition oldHead(repo_);
	if (git_reference_dwim(&reference, repo_, refName))
	{
		GitLinkCommit commit(*this, refName);
		if (!commit.isValid())
			setError(Message::BadCommitish);
		else if (git_repository_set_head_detached(repo_, commit.oid()))
		{
			setError(Message::GitOperationFailed, git_error_last()->message);
		}
	}
	else if (git_repository_set_head(repo_, git_reference_name(reference)))
	{
		setError(Message::GitOperationFailed, git_error_last()->message);
	}

	if (reference != NULL)
		git_reference_free(reference);

	// A merge (or the like) left in progress would otherwise be concluded by the next commit on the new branch,
	// which would get the merged heads as parents.
	if (errorCode() == NULL && oldHead.endsOperation(HeadPosition(repo_), checkout))
		cleanupOperationState();
	return errorCode() == NULL;
}

bool GitLinkRepository::checkoutHead(WolframLibraryData libData, const MLExpr& strategy, const MLExpr& notifyFlags)
{
	if (!isValid())
	{
		// keep the reason the constructor found, if any
		if (errorCode() == NULL)
			setError(Message::BadRepo);
		return false;
	}
	git_error_clear();

	git_checkout_options opts;

	git_checkout_options_init(&opts, GIT_CHECKOUT_OPTIONS_VERSION);

	if (strategy.contains("Safe"))
		opts.checkout_strategy |= GIT_CHECKOUT_SAFE;
	if (strategy.contains("Force"))
		opts.checkout_strategy |= GIT_CHECKOUT_FORCE;
	if (strategy.contains("RecreateMissing"))
		opts.checkout_strategy |= GIT_CHECKOUT_RECREATE_MISSING;
	if (strategy.contains("AllowConflicts"))
		opts.checkout_strategy |= GIT_CHECKOUT_ALLOW_CONFLICTS;
	if (strategy.contains("RemoveUntracked"))
		opts.checkout_strategy |= GIT_CHECKOUT_REMOVE_UNTRACKED;
	if (strategy.contains("RemoveIgnored"))
		opts.checkout_strategy |= GIT_CHECKOUT_REMOVE_IGNORED;
	if (strategy.contains("UpdateOnly"))
		opts.checkout_strategy |= GIT_CHECKOUT_UPDATE_ONLY;
	if (strategy.contains("DontUpdateIndex"))
		opts.checkout_strategy |= GIT_CHECKOUT_DONT_UPDATE_INDEX; // docs say this implies GIT_CHECKOUT_DONT_WRITE_INDEX
	if (strategy.contains("NoRefresh"))
		opts.checkout_strategy |= GIT_CHECKOUT_NO_REFRESH;
	if (strategy.contains("SkipUnmerged"))
		opts.checkout_strategy |= GIT_CHECKOUT_SKIP_UNMERGED;
	if (strategy.contains("UseOurs"))
		opts.checkout_strategy |= GIT_CHECKOUT_USE_OURS;
	if (strategy.contains("UseTheirs"))
		opts.checkout_strategy |= GIT_CHECKOUT_USE_THEIRS;
	if (strategy.contains("DisablePathspecMatch"))
		opts.checkout_strategy |= GIT_CHECKOUT_DISABLE_PATHSPEC_MATCH;
	if (strategy.contains("SkipLockedDirectories"))
		opts.checkout_strategy |= GIT_CHECKOUT_SKIP_LOCKED_DIRECTORIES;
	if (strategy.contains("DontOverwriteIgnored"))
		opts.checkout_strategy |= GIT_CHECKOUT_DONT_OVERWRITE_IGNORED;
	if (strategy.contains("ConflictStyleMerge"))
		opts.checkout_strategy |= GIT_CHECKOUT_CONFLICT_STYLE_MERGE;
	if (strategy.contains("ConflictStyleDiff3"))
		opts.checkout_strategy |= GIT_CHECKOUT_CONFLICT_STYLE_DIFF3;
	if (strategy.contains("DontRemoveExisting"))
		opts.checkout_strategy |= GIT_CHECKOUT_DONT_REMOVE_EXISTING;
	if (strategy.contains("DontWriteIndex"))
		opts.checkout_strategy |= GIT_CHECKOUT_DONT_WRITE_INDEX;
	if (strategy.contains("UpdateSubmodules"))
		opts.checkout_strategy |= GIT_CHECKOUT_UPDATE_SUBMODULES; // docs say not implemented yet
	if (strategy.contains("UpdateSubmodulesIfChanged"))
		opts.checkout_strategy |= GIT_CHECKOUT_UPDATE_SUBMODULES_IF_CHANGED; // docs say not implemented yet

	if (notifyFlags.containsKey("Conflict"))
		opts.notify_flags |= GIT_CHECKOUT_NOTIFY_CONFLICT;
	if (notifyFlags.containsKey("Dirty"))
		opts.notify_flags |= GIT_CHECKOUT_NOTIFY_DIRTY;
	if (notifyFlags.containsKey("Updated"))
		opts.notify_flags |= GIT_CHECKOUT_NOTIFY_UPDATED;
	if (notifyFlags.containsKey("Untracked"))
		opts.notify_flags |= GIT_CHECKOUT_NOTIFY_UNTRACKED;
	if (notifyFlags.containsKey("Ignored"))
		opts.notify_flags |= GIT_CHECKOUT_NOTIFY_IGNORED;
	if (notifyFlags.containsKey("All"))
		opts.notify_flags |= GIT_CHECKOUT_NOTIFY_ALL;

	if (!git_checkout_head(repo_, &opts))
		return true;

	setError(Message::CheckoutFailed, git_error_last()->message);
	return false;
}


void GitLinkRepository::writeProperties(MLINK lnk, bool shortForm) const
{
	if (isValid())
	{
		MLHelper helper(lnk);

		helper.beginFunction("Association");

		if (!shortForm)
		{
			git_reference* headReference = NULL;
			git_repository_head(&headReference, repo_);
			if (headReference != NULL)
			{
				const char* branchName;
				helper.putRule("HEAD", git_reference_name(headReference));
				if (!git_branch_name(&branchName, headReference))
					helper.putRule("HeadBranch", branchName);
				git_reference_free(headReference);
			}
			helper.putRule("ShallowQ", git_repository_is_shallow(repo_));
			helper.putRule("EmptyQ", git_repository_is_empty(repo_));
			helper.putRule("UnbornHeadQ", git_repository_head_unborn(repo_));
		}
		helper.putRule("BareQ", git_repository_is_bare(repo_));
		helper.putRule("GitDirectory", PathString(git_repository_path(repo_)));

		helper.putRule("WorkingDirectory");
		if (git_repository_workdir(repo_) == NULL)
			helper.putSymbol("None");
		else
			helper.putString(PathString(git_repository_workdir(repo_)));

		if (!shortForm)
		{
			helper.putRule("DetachedHeadQ", git_repository_head_detached(repo_));
			helper.putRule("Namespace", git_repository_get_namespace(repo_));
			helper.putRule("State", (git_repository_state_t) git_repository_state(repo_));

			helper.putRule("Conflicts");
			writeConflictList_(helper);

			helper.putRule("Remotes");
			writeRemotes(helper);

			helper.putRule("LocalBranches");
			writeBranchList_(helper, GIT_BRANCH_LOCAL);

			helper.putRule("RemoteBranches");
			writeBranchList_(helper, GIT_BRANCH_REMOTE);

			helper.putRule("Tags");
			writeTagList_(helper);
		}
	}
	else
		MLPutSymbol(lnk, "$Failed");
}

void GitLinkRepository::writeConflictList_(MLHelper& helper) const
{
	git_index* index;
	const git_index_entry* ancestor;
	const git_index_entry* ours;
	const git_index_entry* theirs;

	helper.beginList();
	if (this->index(&index) == 0)
	{
		git_index_conflict_iterator* it = NULL;
		git_index_conflict_iterator_new(&it, index);
		while (it && !git_index_conflict_next(&ancestor, &ours, &theirs, it))
		{
			helper.beginFunction("Association");
			helper.putRule("AncestorFileName", (ancestor != NULL) ? ancestor->path : NULL, "None");
			helper.putRule("OurFileName", (ours != NULL) ? ours->path : NULL, "None");
			helper.putRule("TheirFileName", (theirs != NULL) ? theirs->path : NULL, "None");
			helper.endFunction();
		}
		git_index_conflict_iterator_free(it);
		git_index_free(index);
	}
	helper.endList();
}

void GitLinkRepository::writeRemotes(MLHelper& helper) const
{
	git_strarray remotesList;
	helper.beginFunction("Association");
	if (!git_remote_list(&remotesList, repo_))
	{
		for (size_t i = 0; i < remotesList.count; i++)
		{
			git_remote* remote;
			git_strarray refspecs;
			if (git_remote_lookup(&remote, repo_, remotesList.strings[i]) != 0)
				continue;

			helper.putRule(remotesList.strings[i]);

			helper.beginFunction("Association");
			helper.putRule("FetchURL", git_remote_url(remote));
			helper.putRule("PushURL",
				(git_remote_pushurl(remote) == NULL) ?
					git_remote_url(remote) : git_remote_pushurl(remote));
			helper.putRule("FetchRefSpecs");
			helper.beginList();
			if (git_remote_get_fetch_refspecs(&refspecs, remote) == 0)
			{
				for (size_t j = 0; j < refspecs.count; j++)
					helper.putString(refspecs.strings[j]);
				git_strarray_dispose(&refspecs);
			}
			helper.endList();
			helper.putRule("PushRefSpecs");
			helper.beginList();
			if (git_remote_get_push_refspecs(&refspecs, remote) == 0)
			{
				for (size_t j = 0; j < refspecs.count; j++)
					helper.putString(refspecs.strings[j]);
				git_strarray_dispose(&refspecs);
			}
			helper.endList();
			helper.endFunction();

			git_remote_free(remote);
		}
		git_strarray_dispose(&remotesList);
	}
	helper.endFunction();
}

void GitLinkRepository::writeBranchList_(MLHelper& helper, git_branch_t flag) const
{
	git_branch_iterator* it;
	git_reference* ref;
	git_branch_t refType;

	helper.beginList();
	if (git_branch_iterator_new(&it, repo_, flag) == 0)
	{
		while (!git_branch_next(&ref, &refType, it))
		{
			const char* branchName;
			git_branch_name(&branchName, ref);
			helper.putString(branchName);
			git_reference_free(ref);
		}
		git_branch_iterator_free(it);
	}
	helper.endList();
}

void GitLinkRepository::writeTagList_(MLHelper& helper) const
{
	git_strarray tagNames;
	helper.beginList();
	if (!git_tag_list(&tagNames, repo_))
	{
		for (size_t i = 0; i < tagNames.count; i++)
			helper.putString(tagNames.strings[i]);
		git_strarray_dispose(&tagNames);
	}
	helper.endList();
}

int GitLinkRepository::index(git_index** index) const
{
	*index = NULL;
	if (!isValid())
		return GIT_ERROR;
	int err = git_repository_index(index, repo_);
	if (err == 0 && (err = git_index_read(*index, false)) != 0)
	{
		git_index_free(*index);
		*index = NULL;
	}
	return err;
}

git_revwalk* GitLinkRepository::revWalker() const
{
	if (revWalker_ == NULL && isValid())
		git_revwalk_new(&revWalker_, repo_);
	return revWalker_;
}
