/*
 *  gitLink
 *
 *  GitResetRepo: git reset --soft, --mixed or --hard to a commit (git reset without paths), after git's
 *  builtin/reset.c.
 *
 */

#include <cstring>
#include <string>
#include <vector>

#include "mathlink.h"
#include "WolframLibrary.h"
#include "git2.h"
#include "git2/sys/errors.h"
#include "GitLinkRepository.h"
#include "GitLinkCommit.h"
#include "Message.h"
#include "MLHelper.h"

// The names of messages that only GitResetRepo has: GitResetRepo::unmerged, GitResetRepo::sparse and
// GitResetRepo::notuptodate. (It also has its own noindex and cantwriteindex messages, which unlike General's show the
// detail that it gives them.)
static const char* UnmergedMessage = "unmerged";
static const char* SparseMessage = "sparse";
static const char* NotUpToDateMessage = "notuptodate";

namespace
{
	enum ResetMode { ResetSoft, ResetMixed, ResetHard };

	/// The ref that moves when HEAD moves: the branch HEAD is on, at the end of any chain of symbolic refs, which
	/// doesn't exist yet if HEAD is unborn, or HEAD itself if it is detached. symbolicRefs are the symbolic refs on
	/// the way (HEAD, unless it is detached, and any symbolic branch it is on). Returns 0, or a libgit2 error.
	int headTerminalRef(git_repository* repo, std::string& name, std::vector<std::string>& symbolicRefs)
	{
		name = "HEAD";
		symbolicRefs.clear();
		// as many symbolic refs as libgit2 follows
		for (int nesting = 0; nesting <= 5; nesting++)
		{
			git_reference* ref = NULL;
			int err = git_reference_lookup(&ref, repo, name.c_str());
			if (err == GIT_ENOTFOUND)
			{
				git_error_clear();
				return 0;
			}
			if (err != 0)
				return err;
			bool symbolic = (git_reference_type(ref) == GIT_REFERENCE_SYMBOLIC);
			if (symbolic)
			{
				symbolicRefs.push_back(name);
				name = git_reference_symbolic_target(ref);
			}
			git_reference_free(ref);
			if (!symbolic)
				return 0;
		}
		git_error_set_str(GIT_ERROR_REFERENCE, "HEAD is a chain of too many symbolic references");
		return GIT_ERROR;
	}

	/// Adds an entry to the reflog of the ref, if it has one
	void appendToReflog(git_repository* repo, const std::string& name, const git_oid* oid, const char* message)
	{
		git_reflog* reflog = NULL;
		git_signature* who = NULL;
		// as libgit2 does for the reflogs it writes
		if (git_reference_has_log(repo, name.c_str()) == 1 && git_reflog_read(&reflog, repo, name.c_str()) == 0 &&
			(git_signature_default(&who, repo) == 0 || git_signature_now(&who, "unknown", "unknown") == 0) &&
			git_reflog_append(reflog, oid, who, message) == 0)
		{
			git_reflog_write(reflog);
		}
		git_signature_free(who);
		git_reflog_free(reflog);
		git_error_clear();
	}

	int collectSubmodule(const char* root, const git_tree_entry* entry, void* payload)
	{
		if (git_tree_entry_filemode(entry) == GIT_FILEMODE_COMMIT)
		{
			git_index_entry indexEntry;
			memset(&indexEntry, 0, sizeof(indexEntry));
			indexEntry.mode = GIT_FILEMODE_COMMIT;
			git_oid_cpy(&indexEntry.id, git_tree_entry_id(entry));
			auto submodules = (std::vector<std::pair<std::string, git_index_entry>>*) payload;
			submodules->push_back(std::make_pair(std::string(root) + git_tree_entry_name(entry), indexEntry));
		}
		return 0;
	}

	/// git reset --hard (without --recurse-submodules) leaves the working trees of submodules alone, but libgit2's
	/// checkout deletes the directory of a submodule which the target doesn't have, and of an untracked one which
	/// the target has, with any changes in them. So, in the index (in memory) which is the checkout's baseline, this
	/// removes the submodules which the target doesn't have, whose directories then are untracked, which the checkout
	/// leaves alone, and adds those of the target whose directories exist and are untracked, which the checkout then
	/// expects. (A directory that has files in the index is not a submodule's working tree: the checkout removes those
	/// files, and then makes the submodule's empty directory, as git does.) Returns the paths of the submodules removed.
	std::vector<std::string> keepSubmoduleWorkingTrees(git_repository* repo, git_index* index, git_tree* tree)
	{
		std::vector<std::string> removed;
		for (size_t i = 0; i < git_index_entrycount(index); i++)
		{
			const git_index_entry* entry = git_index_get_byindex(index, i);
			if (entry->mode != GIT_FILEMODE_COMMIT)
				continue;
			git_tree_entry* treeEntry = NULL;
			if (git_tree_entry_bypath(&treeEntry, tree, entry->path) != 0 ||
				git_tree_entry_filemode(treeEntry) != GIT_FILEMODE_COMMIT)
				removed.push_back(entry->path);
			git_tree_entry_free(treeEntry);
		}
		for (const std::string& path : removed)
			git_index_remove_bypath(index, path.c_str());

		std::vector<std::pair<std::string, git_index_entry>> submodules;
		if (git_repository_workdir(repo) != NULL)
			git_tree_walk(tree, GIT_TREEWALK_PRE, collectSubmodule, &submodules);
		for (auto& submodule : submodules)
		{
			size_t position;
			submodule.second.path = submodule.first.c_str();
			if (git_index_find(&position, index, submodule.second.path) != 0 &&
				git_index_find_prefix(&position, index, (submodule.first + "/").c_str()) != 0 &&
				GitLinkRepository::pathExists(git_repository_workdir(repo) + submodule.first, true))
				git_index_add(index, &submodule.second);
		}
		git_error_clear();
		return removed;
	}

	/// As git reset --hard does for a submodule which the target doesn't have, once the checkout is done: removes its
	/// directory if it is empty (as it is if the submodule wasn't initialized), and then its parents while they are
	/// empty, unless the target has them (as an empty submodule). A directory with files in it stays.
	void removeEmptySubmoduleDirectories(git_repository* repo, git_tree* tree, const std::vector<std::string>& paths)
	{
		if (git_repository_workdir(repo) == NULL)
			return;
		const std::string workdir = git_repository_workdir(repo);
		for (std::string path : paths)
		{
			while (!path.empty())
			{
				git_tree_entry* treeEntry = NULL;
				bool inTarget = (git_tree_entry_bypath(&treeEntry, tree, path.c_str()) == 0);
				git_tree_entry_free(treeEntry);
				if (inTarget || !GitLinkRepository::removeEmptyDirectory(workdir + path))
					break;
				size_t slash = path.rfind('/');
				path = (slash == std::string::npos) ? std::string() : path.substr(0, slash);
			}
		}
		git_error_clear();
	}

	/// Whether the working tree is a sparse checkout, or has files which git is told to leave alone: core.sparseCheckout
	/// is true, or an index entry has the skip-worktree bit (as those outside of a sparse checkout have). libgit2
	/// doesn't support sparse checkouts: its git_index_read_tree drops the skip-worktree bits, which git reset keeps
	/// (builtin/reset.c, update_index_from_diff), so that the files outside of the sparse checkout would look deleted,
	/// and its checkout writes those files.
	bool sparseCheckout(git_repository* repo, git_index* index)
	{
		git_config* config = NULL;
		int sparse = 0;
		if (git_repository_config(&config, repo) == 0 && git_config_get_bool(&sparse, config, "core.sparseCheckout") != 0)
			sparse = 0;
		git_config_free(config);
		git_error_clear();
		for (size_t i = 0; !sparse && i < git_index_entrycount(index); i++)
			sparse = (git_index_get_byindex(index, i)->flags_extended & GIT_INDEX_ENTRY_SKIP_WORKTREE) != 0;
		return sparse != 0;
	}

	/// For a hard reset to the tree, the path of a file with changes which the reset would overwrite or remove, though
	/// its index entry is marked as assume-unchanged (git update-index --assume-unchanged), or an empty string if there
	/// is none. git reset --hard trusts that mark only for the files that the target has as the index has them, which
	/// it overwrites and which keep the mark, and refuses to change a file whose entry it doesn't trust and which has
	/// changes (unpack-trees' oneway_merge and verify_uptodate). libgit2's forced checkout would overwrite or remove
	/// such a file, and its diff hides changes to it. So this diffs the working tree with a copy of those entries that
	/// has neither the mark nor the times and sizes of the files, so that each file's content is compared. A file
	/// which is missing is not a change, as in git, but a directory in its place is. kept gets the paths of the entries
	/// which keep the mark.
	std::string changedAssumeUnchangedFile(git_repository* repo, git_index* index, git_tree* tree,
		std::vector<std::string>& kept)
	{
		kept.clear();
		if (git_repository_workdir(repo) == NULL)
			return std::string();
		std::vector<std::string> paths;
		git_index* entries = NULL;
		for (size_t i = 0; i < git_index_entrycount(index); i++)
		{
			const git_index_entry* entry = git_index_get_byindex(index, i);
			// git leaves conflicts and submodules alone here
			if ((entry->flags & GIT_INDEX_ENTRY_VALID) == 0 || git_index_entry_is_conflict(entry) ||
				entry->mode == GIT_FILEMODE_COMMIT)
				continue;
			git_tree_entry* treeEntry = NULL;
			const bool unchanged = (git_tree_entry_bypath(&treeEntry, tree, entry->path) == 0 &&
				git_tree_entry_filemode(treeEntry) == (git_filemode_t) entry->mode &&
				git_oid_equal(git_tree_entry_id(treeEntry), &entry->id));
			git_tree_entry_free(treeEntry);
			if (unchanged)
			{
				kept.push_back(entry->path);
				continue;
			}
			git_index_entry copy = *entry;
			copy.flags &= ~GIT_INDEX_ENTRY_VALID;
			memset(&copy.ctime, 0, sizeof(copy.ctime));
			memset(&copy.mtime, 0, sizeof(copy.mtime));
			copy.file_size = 0;
			if ((entries == NULL && git_index_new(&entries) != 0) || git_index_add(entries, &copy) != 0)
			{
				// if in doubt, refuse
				git_index_free(entries);
				git_error_clear();
				return entry->path;
			}
			paths.push_back(entry->path);
		}

		std::string changed;
		if (!paths.empty())
		{
			std::vector<char*> pathspec;
			for (std::string& path : paths)
				pathspec.push_back(&path[0]);
			git_diff_options opts;
			git_diff_options_init(&opts, GIT_DIFF_OPTIONS_VERSION);
			opts.flags = GIT_DIFF_DISABLE_PATHSPEC_MATCH | GIT_DIFF_INCLUDE_TYPECHANGE | GIT_DIFF_INCLUDE_UNREADABLE;
			opts.pathspec.strings = pathspec.data();
			opts.pathspec.count = pathspec.size();
			git_diff* diff = NULL;
			if (git_diff_index_to_workdir(&diff, repo, entries, &opts) != 0)
				changed = paths.front();
			for (size_t i = 0; diff != NULL && changed.empty() && i < git_diff_num_deltas(diff); i++)
			{
				const git_diff_delta* delta = git_diff_get_delta(diff, i);
				if (delta->status != GIT_DELTA_UNMODIFIED && (delta->status != GIT_DELTA_DELETED ||
						GitLinkRepository::pathExists(git_repository_workdir(repo) + std::string(delta->old_file.path))))
					changed = delta->old_file.path;
			}
			git_diff_free(diff);
		}
		git_index_free(entries);
		git_error_clear();
		return changed;
	}

	/// Clears the assume-unchanged marks of the index's entries (in memory), as libgit2's checkout trusts them where git
	/// reset --hard doesn't: its diff of the baseline index with the target takes an entry with the mark for the
	/// target's, so a file that has no changes wouldn't be updated to the target. (changedAssumeUnchangedFile has
	/// checked that the files which the reset changes have no changes.) Returns 0, or a libgit2 error.
	int clearAssumeUnchanged(git_index* index)
	{
		std::vector<std::string> paths;
		for (size_t i = 0; i < git_index_entrycount(index); i++)
		{
			const git_index_entry* entry = git_index_get_byindex(index, i);
			if ((entry->flags & GIT_INDEX_ENTRY_VALID) != 0 && !git_index_entry_is_conflict(entry))
				paths.push_back(entry->path);
		}
		for (const std::string& path : paths)
		{
			const git_index_entry* entry = git_index_get_bypath(index, path.c_str(), 0);
			if (entry == NULL)
				continue;
			git_index_entry unmarked = *entry;
			unmarked.flags &= ~GIT_INDEX_ENTRY_VALID;
			if (int err = git_index_add(index, &unmarked))
				return err;
		}
		return 0;
	}

	/// The tree of the commit, or of none (an unborn HEAD) the empty tree. Returns 0, or a libgit2 error.
	int targetTree(git_repository* repo, GitLinkCommit* commit, git_tree** tree)
	{
		if (commit != NULL)
			return (commit->commit() == NULL) ? GIT_ERROR : git_commit_tree(tree, commit->commit());
		git_oid emptyTree;
		int err = git_oid_fromstr(&emptyTree, "4b825dc642cb6eb9a060e54bf8d69288fbee4904");
		return (err != 0) ? err : git_tree_lookup(tree, repo, &emptyTree);
	}
}

/// GL`GitResetRepo[gitDirectory, rev, mode]: git reset --soft, --mixed or --hard to the commit rev, with mode "Soft",
/// "Mixed" or "Hard". It returns the commit's GitObject, $Failed, or None when rev is HEAD and HEAD is unborn: as git
/// does, that resets the index (and with "Hard", the working tree) to the empty tree, and leaves HEAD alone.
EXTERN_C DLLEXPORT int GitResetRepo(WolframLibraryData libData, MLINK lnk)
{
	const char* functionName = "GitResetRepo";
	long argCount;
	MLCheckFunction(lnk, "List", &argCount);

	GitLinkRepository repo(lnk);
	MLString revArg(lnk);
	MLString modeArg(lnk);

	if (!repo.isValid())
	{
		repo.mlHandleError(libData, functionName);
		MLPutSymbol(lnk, "$Failed");
		return LIBRARY_NO_ERROR;
	}

	// GitResetRepo gives the mode's name in this form
	ResetMode mode = ResetMixed;
	bool validMode = (modeArg.str() != NULL);
	if (validMode && strcmp(modeArg, "Soft") == 0)
		mode = ResetSoft;
	else if (validMode && strcmp(modeArg, "Hard") == 0)
		mode = ResetHard;
	else if (validMode)
		validMode = (strcmp(modeArg, "Mixed") == 0);
	if (revArg.str() == NULL || !validMode)
	{
		MLHandleError(libData, functionName, Message::InvalidArguments);
		MLPutSymbol(lnk, "$Failed");
		return LIBRARY_NO_ERROR;
	}

	git_repository* lgRepo = repo.repo();
	const bool bare = git_repository_is_bare(lgRepo);
	// git takes @ for HEAD
	const std::string rev = (strcmp(revArg, "@") == 0) ? "HEAD" : revArg.str();
	// A NUL ends the C string that libgit2 gets, so that "HEAD\0x" would be taken for HEAD.
	const bool revHasNul = (strlen(revArg) != (size_t) revArg.length());
	const char* err = NULL;
	std::string errParam;
	git_index* index = NULL;
	git_tree* tree = NULL;
	std::vector<std::string> keptAssumeUnchanged;

	git_error_clear();
	git_oid oldHead;
	const bool headHasCommit = (git_reference_name_to_id(&oldHead, lgRepo, "HEAD") == 0);
	git_error_clear();
	// As git does, a reset to an unborn HEAD resets the index (and the working tree) to the empty tree, and leaves
	// HEAD alone.
	const bool unborn = (rev == "HEAD" && !headHasCommit);
	GitLinkCommit target(repo, unborn ? "HEAD" : rev.c_str());

	if (revHasNul || (!unborn && !target.isValid()))
		err = Message::BadCommitish;
	// git refuses a mixed reset in a bare repo, and a hard one outside of a working tree
	else if (mode != ResetSoft && bare)
		err = Message::BareRepo;
	else if (!bare && repo.index(&index) != 0)
	{
		err = Message::NoIndex;
		errParam = gitErrorMessage("the index could not be read");
	}
	// A soft reset leaves the index alone, so git refuses one that would leave a merge in progress, or conflicts, to
	// be concluded on another commit.
	else if (mode == ResetSoft && (GitLinkRepository::pathExists(std::string(git_repository_path(lgRepo)) + "MERGE_HEAD") ||
			(index != NULL && git_index_has_conflicts(index))))
		err = UnmergedMessage;
	// git reset keeps a sparse checkout, which libgit2 can't (see sparseCheckout), so refuse to change the index or the
	// working tree of one. A soft reset changes neither.
	else if (mode != ResetSoft && sparseCheckout(lgRepo, index))
	{
		err = SparseMessage;
		errParam = modeArg.str();
	}
	else if (mode != ResetSoft && targetTree(lgRepo, unborn ? NULL : &target, &tree) != 0)
	{
		err = Message::GitOperationFailed;
		errParam = gitErrorMessage("the tree of the commit could not be read");
	}
	// git locks the index first, and so changes nothing while another program has it locked. libgit2 locks it only to
	// write it, after a hard reset has changed the working tree.
	else if (mode != ResetSoft && GitLinkRepository::pathExists(std::string(git_index_path(index)) + ".lock"))
	{
		err = Message::CantWriteIndex;
		errParam = std::string("the index is locked: ") + git_index_path(index) + ".lock exists";
	}
	// git reset --hard refuses to lose changes to files marked as assume-unchanged (see changedAssumeUnchangedFile)
	else if (mode == ResetHard && !(errParam = changedAssumeUnchangedFile(lgRepo, index, tree, keptAssumeUnchanged)).empty())
		err = NotUpToDateMessage;

	if (err == NULL && mode == ResetHard)
	{
		// Like git reset --hard, update the files that the index has (in any stage) to the target's, and leave
		// untracked files alone, unless they are in the way of the target's files. So the baseline is the index, not
		// HEAD: a file which HEAD has but the index hasn't (git rm --cached) is untracked, and one which the index
		// has but HEAD hasn't (a new file, or a conflict) is removed unless the target has it.
		git_checkout_options opts;
		git_checkout_options_init(&opts, GIT_CHECKOUT_OPTIONS_VERSION);
		opts.checkout_strategy = GIT_CHECKOUT_FORCE | GIT_CHECKOUT_DONT_WRITE_INDEX;
		opts.baseline_index = index;
		const std::vector<std::string> removedSubmodules = keepSubmoduleWorkingTrees(lgRepo, index, tree);
		git_error_clear();
		if (clearAssumeUnchanged(index) != 0 || git_checkout_tree(lgRepo, (git_object*) tree, &opts) != 0)
		{
			err = Message::CheckoutFailed;
			errParam = gitErrorMessage("the files could not be checked out");
			// don't leave changes in the repo's index which weren't written
			git_index_read(index, true);
		}
		else
			removeEmptySubmoduleDirectories(lgRepo, tree, removedSubmodules);
	}

	if (err == NULL && mode != ResetSoft)
	{
		// The index becomes the target's tree. Unchanged entries keep their file times, as do the files that a hard
		// reset checked out, and their assume-unchanged marks, except that a hard reset took those away for the
		// checkout (see clearAssumeUnchanged): as in git, they get them back.
		git_error_clear();
		bool readTree = (git_index_read_tree(index, tree) == 0);
		for (size_t i = 0; readTree && i < keptAssumeUnchanged.size(); i++)
		{
			const git_index_entry* entry = git_index_get_bypath(index, keptAssumeUnchanged[i].c_str(), 0);
			if (entry != NULL && (entry->flags & GIT_INDEX_ENTRY_VALID) == 0)
			{
				git_index_entry marked = *entry;
				marked.flags |= GIT_INDEX_ENTRY_VALID;
				readTree = (git_index_add(index, &marked) == 0);
			}
		}
		if (!readTree || git_index_write(index) != 0)
		{
			err = Message::CantWriteIndex;
			errParam = gitErrorMessage("the index could not be written");
			// don't leave changes in the repo's index which weren't written
			git_index_read(index, true);
		}
	}

	// Once the index (and the working tree) are reset, git goes on to the refs and the end of the operation in
	// progress, even if HEAD can't be moved.
	const bool resetDone = (err == NULL);

	if (resetDone && !unborn)
	{
		// As git's reset_refs: ORIG_HEAD is the old HEAD, which GitResetRepo[repo, "ORIG_HEAD"] goes back to, or none
		// if HEAD was unborn. Like git, go on if it can't be written.
		git_reference* ref = NULL;
		if (headHasCommit)
			git_reference_create(&ref, lgRepo, "ORIG_HEAD", &oldHead, true, "reset: updating ORIG_HEAD");
		else if (git_reference_lookup(&ref, lgRepo, "ORIG_HEAD") == 0)
			git_reference_delete(ref);
		git_reference_free(ref);
		ref = NULL;
		git_error_clear();

		// Move HEAD's branch (or a detached HEAD), with the reflog message of git reset.
		std::string headRef;
		std::vector<std::string> symbolicRefs;
		const std::string logMessage = "reset: moving to " + rev;
		int refErr = headTerminalRef(lgRepo, headRef, symbolicRefs);
		if (refErr == 0)
			refErr = headHasCommit ?
				git_reference_create_matching(&ref, lgRepo, headRef.c_str(), target.oid(), true, &oldHead, logMessage.c_str()) :
				git_reference_create(&ref, lgRepo, headRef.c_str(), target.oid(), true, logMessage.c_str());
		git_reference_free(ref);
		if (refErr != 0)
		{
			err = Message::GitOperationFailed;
			errParam = gitErrorMessage("HEAD could not be moved");
		}
		else
		{
			// git also logs the move in the reflogs of the symbolic refs it went through, HEAD and any symbolic
			// branch, even when the branch stays where it is (e.g., a reset to HEAD). libgit2 logs it in the branch's
			// reflog and HEAD's, and only if the branch moves.
			const bool moved = !headHasCommit || !git_oid_equal(&oldHead, target.oid());
			for (const std::string& name : symbolicRefs)
				if (name != "HEAD" || !moved)
					appendToReflog(lgRepo, name, target.oid(), logMessage.c_str());
		}
	}

	// As git, end a merge, cherry-pick or revert in progress.
	if (resetDone)
		repo.removeBranchState();

	if (err != NULL)
		MLHandleError(libData, functionName, err, errParam.empty() ? NULL : errParam.c_str());

	MLHelper helper(lnk);
	if (err != NULL)
		helper.putSymbol("$Failed");
	else if (unborn)
		helper.putSymbol("None");
	else
		helper.putGitObject(*target.oid(), repo);

	git_tree_free(tree);
	git_index_free(index);
	return LIBRARY_NO_ERROR;
}
