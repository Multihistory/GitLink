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
#include <string>
#include <vector>
#if WIN
#include <filesystem>
#endif

#include "mathlink.h"
#include "WolframLibrary.h"
#include "git2.h"
#include "MergeFactory.h"

#include "GitLinkRepository.h"
#include "GitBlob.h"
#include "GitTree.h"
#include "Message.h"

// Adds the flags of a "MergeStrategy" value to mergeFlags
static void addMergeStrategy(const MLExpr& strategy, int& mergeFlags)
{
	if (!strategy.isString())
		return;
	const char* value = strategy.asString(); // lives as long as strategy
	if (strcmp(value, "Merge") == 0)
		mergeFlags |= GIT_MERGE_FILE_STYLE_MERGE;
	else if (strcmp(value, "Diff3") == 0)
		mergeFlags |= GIT_MERGE_FILE_STYLE_DIFF3;
	else if (strcmp(value, "ZDiff3") == 0)
		mergeFlags |= GIT_MERGE_FILE_STYLE_ZDIFF3;
	else if (strcmp(value, "SimplifiedDiff") == 0)
		mergeFlags |= GIT_MERGE_FILE_SIMPLIFY_ALNUM;
	else if (strcmp(value, "IgnoreWhitespace") == 0)
		mergeFlags |= GIT_MERGE_FILE_IGNORE_WHITESPACE;
	else if (strcmp(value, "IgnoreWhitespaceChange") == 0)
		mergeFlags |= GIT_MERGE_FILE_IGNORE_WHITESPACE_CHANGE;
	else if (strcmp(value, "IgnoreWhitespaceEndOfLine") == 0)
		mergeFlags |= GIT_MERGE_FILE_IGNORE_WHITESPACE_EOL;
	else if (strcmp(value, "Patience") == 0)
		mergeFlags |= GIT_MERGE_FILE_DIFF_PATIENCE;
	else if (strcmp(value, "Minimal") == 0)
		mergeFlags |= GIT_MERGE_FILE_DIFF_MINIMAL;
}

// Opens the file name in the git directory of repo (like MERGE_HEAD, which libgit2 has no API to write)
static FILE* openGitDirFile(git_repository* repo, const char* name, const char* mode)
{
	std::string path = std::string(git_repository_path(repo)) + name;
#if WIN
	// the path is UTF-8, which fopen doesn't take on Windows
	std::wstring wideMode(mode, mode + strlen(mode));
	return _wfopen(std::filesystem::u8path(path).c_str(), wideMode.c_str());
#else
	return fopen(path.c_str(), mode);
#endif
}

static bool writeGitDirFile(git_repository* repo, const char* name, const std::string& contents)
{
	FILE* file = openGitDirFile(repo, name, "wb");
	if (file == NULL)
		return false;
	bool success = (fwrite(contents.data(), 1, contents.size(), file) == contents.size());
	return (fclose(file) == 0) && success;
}

// The contents of the file name in the git directory of repo, or "" if there is no such file
static std::string readGitDirFile(git_repository* repo, const char* name)
{
	std::string contents;
	FILE* file = openGitDirFile(repo, name, "rb");
	if (file)
	{
		char buffer[256];
		size_t length;
		while ((length = fread(buffer, 1, sizeof(buffer), file)) > 0)
			contents.append(buffer, length);
		fclose(file);
	}
	return contents;
}

static int appendOid(const git_oid* oid, void* payload)
{
	static_cast<std::vector<git_oid>*>(payload)->push_back(*oid);
	return 0;
}

bool MergeFactory::addMergeHeads(const GitLinkRepository& repo, GitLinkCommitDeque& parents)
{
	git_repository* r = repo.repo();
	git_oid headOid;
	std::vector<git_oid> heads;

	if (!repo.isValid() || parents.size() != 1 || git_repository_state(r) != GIT_REPOSITORY_STATE_MERGE ||
		git_reference_name_to_id(&headOid, r, "HEAD") != 0 || !git_oid_equal(parents.front().oid(), &headOid))
		return false;
	heads.push_back(headOid);
	if (git_repository_mergehead_foreach(r, appendOid, &heads) != 0)
		return false;

	// Like git commit, drop duplicate heads, and unless the merge doesn't allow fast-forwards (MERGE_MODE
	// is no-ff), drop the heads which are ancestors of others (like HEAD, when it can be fast-forwarded to
	// one of the merged heads).
	bool noFastForward = (readGitDirFile(r, "MERGE_MODE").find("no-ff") != std::string::npos);
	GitLinkCommitDeque mergeParents;
	for (size_t i = 0; i < heads.size(); i++)
	{
		bool isRedundant = false;
		for (size_t j = 0; j < heads.size() && !isRedundant; j++)
		{
			if (j == i)
				continue;
			if (git_oid_equal(&heads[i], &heads[j]))
				isRedundant = (j < i);
			else
				isRedundant = !noFastForward && git_graph_descendant_of(r, &heads[j], &heads[i]) == 1;
		}
		if (!isRedundant)
		{
			mergeParents.push_back(GitLinkCommit(repo, &heads[i]));
			if (!mergeParents.back().isValid())
				return false;
		}
	}
	parents = mergeParents;
	return true;
}

bool MergeFactory::writeMergeState_(const git_oid& headOid)
{
	git_repository* repo = repo_.repo();
	std::string mergeHeads;
	for (GitLinkCommit& c : strippedMergeSources_)
		if (!git_oid_equal(c.oid(), &headOid))
			mergeHeads += std::string(git_oid_tostr_s(c.oid())) + "\n";

	// as git merge writes them, and MERGE_HEAD last, since it's what puts the repo in the merge state
	if (writeGitDirFile(repo, "MERGE_MODE", allowFastForward_ ? "" : "no-ff") &&
		writeGitDirFile(repo, "MERGE_HEAD", mergeHeads))
		return true;
	repo_.cleanupOperationState();
	return false;
}

bool MergeFactory::indexDiffersFromHead_(const git_oid& headOid) const
{
	git_repository* repo = repo_.repo();
	git_commit* head = NULL;
	git_tree* headTree = NULL;
	git_diff* diff = NULL;
	git_index* index = NULL;
	bool differs = true;

	// With no index given, the diff re-reads the repo's index from disk if it changed there.
	if (git_commit_lookup(&head, repo, &headOid) == 0 && git_commit_tree(&headTree, head) == 0 &&
		git_diff_tree_to_index(&diff, repo, headTree, NULL, NULL) == 0 && repo_.index(&index) == 0)
		differs = (git_diff_num_deltas(diff) > 0 || git_index_has_conflicts(index));

	git_index_free(index);
	git_diff_free(diff);
	git_tree_free(headTree);
	git_commit_free(head);
	return differs;
}

bool MergeFactory::initialize(MergeFactoryMergeType mergeType)
{
	if (!repo_.isValid())
	{
		resultFailureType_ = "InvalidArguments";
		return false;
	}

	if (argv_.length() < 9)
	{
		resultFailureType_ = "InvalidArguments";
		return false;
	}

	// Arg2: Merge heads
	mergeSources_ = {repo_, argv_.part(2)};
	if (!mergeSources_.isValid())
	{
		resultFailureType_ = "InvalidSource";
		return false;
	}

	// Arg3: Destination reference
	if (argv_.part(3).isString())
	{
		dest_ = new GitLinkCommit(repo_, argv_.part(3));
		if (!dest_->isValid())
		{
			resultFailureType_ = "InvalidDestination";
			return false;
		}
		mergeSources_.push_front(*dest_);
	}
	else
	{
		// None is acceptable, as long as there are enough branches to create a merge
		if (!argv_.part(3).testSymbol("None"))
			resultFailureType_ = "InvalidDestination";
		else if (mergeSources_.size() < 2)
			resultFailureType_ = "InvalidSource";
		else
			resultFailureType_ = NULL;
		if (resultFailureType_)
			return false;
	}

	// Arg4: Commit message
	if (argv_.part(4).isString())
	{
		MLExpr arg4 = argv_.part(4); // retain the expr long enough so that we can get the string
		commitMessage_ = arg4.asString();
	}

	// Arg5: Callbacks
	if (argv_.part(5).isList() && argv_.part(5).length() == 3)
	{
		conflictFunctions_ = argv_.part(5).part(1);
		finalFunctions_ = argv_.part(5).part(2);
		progressFunction_ = argv_.part(5).part(3);
	}
	else
	{
		resultFailureType_ = "InvalidArguments";
		return false;
	}

	// Args 6, 7, 8: AllowCommit, AllowFastForward, AllowIndexChanges
	allowCommit_ = argv_.part(6).testSymbol("True");
	allowFastForward_ = argv_.part(7).testSymbol("True");
	allowIndexChanges_ = argv_.part(8).testSymbol("True");

	// Arg 9: MergeStrategy, a string or a list of strings
	mergeFlags_ = GIT_MERGE_FILE_DEFAULT;
	MLExpr strategies = argv_.part(9);
	if (strategies.isList())
	{
		for (int i = 1; i <= strategies.length(); i++)
			addMergeStrategy(strategies.part(i), mergeFlags_);
	}
	else
		addMergeStrategy(strategies, mergeFlags_);

	return true;
}

void MergeFactory::mlHandleError(WolframLibraryData libData, const char* functionName) const
{
	if (!repo_.isValid())
	{
		repo_.mlHandleError(libData, functionName);
		return;
	}
	GitLinkSuperClass::mlHandleError(libData, functionName);
};

void MergeFactory::write(MLINK lnk)
{
	if (resultSuccess_)
		GitLinkCommit(repo_, &resultOid_).write(lnk);
	else
	{
		MLPutFunction(lnk, "Failure", 2);
		MLPutString(lnk, resultFailureType_ ? resultFailureType_ : "GitWriteFailed");
		if (resultFailureData_.isNull())
			MLPutFunction(lnk, "Association", 0);
		else
			resultFailureData_.putToLink(lnk);
	}
}

void MergeFactory::setOperationInProgressFailure_(WolframLibraryData libData)
{
	MLHelper failureData(libData->getMathLinkEnvironment(libData), resultFailureData_);
	resultFailureType_ = "MergeNotAllowed";

	failureData.beginFunction("Association");
	failureData.putRule("MessageTemplate");
	failureData.putMessage("GitMerge", "inprogress");
	failureData.putRule("MessageParameters");
	failureData.beginList();
	failureData.putString(RepoStateName(git_repository_state(repo_.repo())));
	failureData.endList();
	failureData.endFunction();
}

void MergeFactory::doMerge(WolframLibraryData libData)
{
	git_repository* repo = repo_.repo();

	// Like git merge, don't merge into the branch which is checked out while a merge is in progress: the checkout of
	// the result would end it, and drop the heads it merges. (Another operation in progress, like a cherry-pick, is
	// ended by the checkout as by git checkout, and only an index-only merge is refused then, below. Earlier versions
	// of GitLink left CHERRY_PICK_HEAD behind after the commit of a cherry-pick.)
	if (destIsHead_() && git_repository_state(repo) == GIT_REPOSITORY_STATE_MERGE)
	{
		setOperationInProgressFailure_(libData);
		return;
	}

	if (!buildStrippedMergeSources_())
		return;

	if (strippedMergeSources_.size() == 1 && allowFastForward_)
	{
		resultSuccess_ = true;
		git_oid_cpy(&resultOid_, strippedMergeSources_.front().oid());
		return;
	}

	// An index-only merge stores the result in the index and the working tree, and leaves the merge in progress,
	// like git merge --no-commit does, so that the next commit on HEAD is the merge commit (see addMergeHeads). That
	// can only be done for the branch which is checked out, when no other merge (or the like) is in progress, and the
	// result is its commit. Like git, refuse if the index has changes (staged files, or conflicts): the merge commit
	// would include them, and a SAFE checkout can overwrite a staged file. Check all of that before merging, so that
	// the conflict functions don't run for nothing.
	bool indexOnly = !allowCommit_ && allowIndexChanges_;
	git_oid headOid;
	memset(&headOid, 0, sizeof(headOid));
	if (indexOnly)
	{
		if (!destIsHead_() || git_repository_is_bare(repo) || git_reference_name_to_id(&headOid, repo, "HEAD") != 0)
		{
			resultFailureType_ = "MergeNotAllowed";
			return;
		}
		if (repo_.operationInProgress())
		{
			setOperationInProgressFailure_(libData);
			return;
		}
		if (indexDiffersFromHead_(headOid))
		{
			resultFailureType_ = "IndexConflicts";
			return;
		}
	}

	git_tree* workingTree = NULL;
	git_index* workingIndex = NULL;
	git_merge_options opts;
	MLExpr remainingConflicts;
	bool baseFailed = false;
	bool mergeFailed = false;
	bool indexWriteFailed = false;
	std::vector<git_oid> mergedOids; // the heads merged so far

	git_merge_options_init(&opts, GIT_MERGE_OPTIONS_VERSION);
	opts.file_flags = (git_merge_file_flag_t) mergeFlags_;
//	opts.tree_flags = GIT_MERGE_TREE_FIND_RENAMES; // hmm...this just seems hopelessly broken in libgit2 0.23.x (?!  STASHLINK-107)

	for (GitLinkCommit& c : strippedMergeSources_)
	{
		// exit early first time through
		if (mergedOids.empty())
		{
			mergedOids.push_back(*c.oid());
			continue;
		}

		if (workingIndex)
			git_index_free(workingIndex);
		workingIndex = NULL;

		if (mergedOids.size() == 1)
		{
			// Merging two commits: libgit2 finds the merge base, and builds a virtual one for
			// criss-cross merges.
			git_commit* ourCommit = strippedMergeSources_.front().commit();
			git_commit* theirCommit = c.commit();
			mergeFailed = (ourCommit == NULL || theirCommit == NULL ||
				git_merge_commits(&workingIndex, repo, ourCommit, theirCommit, &opts) != 0);
		}
		else
		{
			// Merging another head into the merge of the previous ones: like git-merge-octopus, use the
			// merge base of this head and all of the heads merged so far. (A single merge base for all
			// of the steps makes the heads which forked earlier revert the changes after their fork.)
			std::vector<git_oid> baseOids(1, *c.oid());
			baseOids.insert(baseOids.end(), mergedOids.begin(), mergedOids.end());
			git_oid baseOid;
			git_tree* baseTree = NULL;
			git_tree* incomingTree = c.copyTree();
			if (git_merge_base_many(&baseOid, repo, baseOids.size(), baseOids.data()) == 0)
				baseTree = GitLinkCommit(repo_, &baseOid).copyTree();
			baseFailed = (baseTree == NULL);
			mergeFailed = (baseFailed || incomingTree == NULL || workingTree == NULL ||
				git_merge_trees(&workingIndex, repo, baseTree, workingTree, incomingTree, &opts) != 0);
			git_tree_free(baseTree);
			git_tree_free(incomingTree);
		}
		mergedOids.push_back(*c.oid());

		if (mergeFailed)
		{
			if (workingIndex)
				git_index_free(workingIndex);
			workingIndex = NULL;
			break;
		}

		remainingConflicts = handleConflicts(libData, workingIndex);
		if (remainingConflicts.length() > 0)
			break;

		// serialize the resulting tree and go again
		git_oid workingTreeOid;
		git_tree_free(workingTree);
		workingTree = NULL;
		indexWriteFailed = (git_index_write_tree_to(&workingTreeOid, workingIndex, repo) != 0 ||
			git_tree_lookup(&workingTree, repo, &workingTreeOid) != 0);
		if (indexWriteFailed)
			break;
	}

	git_tree_free(workingTree);

	if (remainingConflicts.length() > 0)
	{
		MLHelper failureData(libData->getMathLinkEnvironment(libData), resultFailureData_);
		resultFailureType_ = "UnresolvedConflicts";

		failureData.beginFunction("Association");
		failureData.putRule("MessageTemplate");
		failureData.putMessage("GitMerge", "hasconflicts");
		failureData.putRule("Conflicts", remainingConflicts);
		failureData.endFunction();
	}
	else if (baseFailed)
	{
		// with the error-checking that's already happened, this should be impossible
		resultFailureType_ = "InvalidSource";
	}
	else if (indexWriteFailed || mergeFailed)
	{
		resultFailureType_ = "GitWriteFailed";
	}
	else if (allowCommit_)
	{
		// The parents are the heads which were merged: no duplicates, and no heads which were
		// fast-forwarded to others.
		GitTree tree(repo_, workingIndex);
		GitLinkCommit commit(repo_, tree, strippedMergeSources_, NULL, NULL, commitMessage_.c_str());
		if (commit.isValid())
		{
			resultSuccess_ = true;
			git_oid_cpy(&resultOid_, commit.oid());
		}
		else
			resultFailureType_ = "GitWriteFailed";
	}
	else if (indexOnly)
	{
		// Write the merge state, and check out the result (checked above). workingIndex is in memory only, so it
		// can't be written itself.
		git_checkout_options checkoutOpts;
		git_checkout_options_init(&checkoutOpts, GIT_CHECKOUT_OPTIONS_VERSION);
		checkoutOpts.checkout_strategy = GIT_CHECKOUT_SAFE;
		if (!writeMergeState_(headOid))
			resultFailureType_ = "GitWriteFailed";
		else if (git_checkout_index(repo, workingIndex, &checkoutOpts) != 0)
		{
			repo_.cleanupOperationState();
			resultFailureType_ = "WorkingTreeConflicts";
		}
		else
		{
			resultSuccess_ = true;
			git_oid_cpy(&resultOid_, &headOid);
		}
	}
	else
		resultFailureType_ = "MergeNotAllowed";

	if (workingIndex)
		git_index_free(workingIndex);
}

namespace
{
	// A copy of one side of a conflict, which stays valid while the index changes
	struct ConflictSide
	{
		bool present = false;
		git_index_entry entry;
		std::string path;

		void set(const git_index_entry* e)
		{
			present = (e != NULL);
			if (present)
			{
				entry = *e;
				path = e->path;
			}
		}

		const git_index_entry* get()
		{
			if (!present)
				return NULL;
			entry.path = path.c_str();
			return &entry;
		}
	};

	struct Conflict
	{
		ConflictSide ancestor;
		ConflictSide ours;
		ConflictSide theirs;
	};
}

MLExpr MergeFactory::handleConflicts(WolframLibraryData libData, git_index* index)
{
	if (index == NULL || git_index_has_conflicts(index) <= 0)
		return MLExpr();

	// Collect the conflicts before resolving any of them: resolving a conflict changes the index,
	// and that invalidates a conflict iterator.
	std::vector<Conflict> conflicts;
	git_index_conflict_iterator* i = NULL;
	const git_index_entry* ancestor;
	const git_index_entry* ours;
	const git_index_entry* theirs;

	if (git_index_conflict_iterator_new(&i, index) != 0)
		return MLExpr();
	while (!git_index_conflict_next(&ancestor, &ours, &theirs, i))
	{
		conflicts.emplace_back();
		conflicts.back().ancestor.set(ancestor);
		conflicts.back().ours.set(ours);
		conflicts.back().theirs.set(theirs);
	}
	git_index_conflict_iterator_free(i);

	MLExpr result;
	MLINK lnk = libData->getMathLink(libData);
	MLHelper resultHelper(MLLinkEnvironment(lnk), result);

	resultHelper.beginList();

	for (Conflict& conflict : conflicts)
	{
		ancestor = conflict.ancestor.get();
		ours = conflict.ours.get();
		theirs = conflict.theirs.get();
		if (!resolveConflictsWithUserFunction_(libData, index, ancestor, ours, theirs))
		{
			resultHelper.beginFunction("Association");
			putConflictData_(resultHelper, "Our", ours);
			putConflictData_(resultHelper, "Their", theirs);
			putConflictData_(resultHelper, "Ancestor", ancestor);
			resultHelper.endFunction();
		}
	}

	resultHelper.endList();

	return result;
}

bool MergeFactory::resolveConflictsWithUserFunction_(WolframLibraryData libData, git_index* index,
	const git_index_entry* ancestor, const git_index_entry* ours, const git_index_entry* theirs)
{
	MLINK lnk = libData->getMathLink(libData);
	MLExpr handleConflictExpr;
	MLHelper handleConflictHelper(MLLinkEnvironment(lnk), handleConflictExpr);

	handleConflictHelper.beginFunction("GitLink`Private`handleConflicts");

	handleConflictHelper.beginFunction("Association");

	putConflictData_(handleConflictHelper, "Our", ours);
	putConflictData_(handleConflictHelper, "Their", theirs);
	putConflictData_(handleConflictHelper, "Ancestor", ancestor);

	handleConflictHelper.putRule("Repo");
	handleConflictHelper.putRepo(repo_);

	handleConflictHelper.putRule("ConflictFunctions");
	handleConflictHelper.putExpr(conflictFunctions_);

	handleConflictHelper.endAllFunctions();

	MLExpr resolvedConflictExpr = MLToExpr(libData, handleConflictExpr);
	MLExpr resolvedName;
	MLExpr resolvedBlob;
	if (resolvedConflictExpr.testHead("Association") && resolvedConflictExpr.length() >= 2)
	{
		for (int i = 1; i <= resolvedConflictExpr.length(); i++)
			if (resolvedConflictExpr.part(i).isRule())
			{
				if (resolvedConflictExpr.part(i, 1).testString("FileName") && resolvedConflictExpr.part(i, 2).isString())
					resolvedName = resolvedConflictExpr.part(i, 2);
				else if (resolvedConflictExpr.part(i, 1).testString("Blob") && resolvedConflictExpr.part(i, 2).testHead("GitObject"))
					resolvedBlob = resolvedConflictExpr.part(i, 2);
			}
	}

	// Any side of the conflict can be missing (deleted, or added on one side only), but all of the
	// sides have the same path.
	const git_index_entry* conflictEntry = ours ? ours : (theirs ? theirs : ancestor);
	if (conflictEntry && !resolvedName.isNull() && !resolvedBlob.isNull())
	{
		GitBlob blob(resolvedBlob);
		if (blob.isValid() && blob.repo().key() == repo_.key())
		{
			std::string conflictPath = conflictEntry->path;
			git_index_entry resolvedEntry;
			memcpy((void*)&resolvedEntry, (void*)conflictEntry, sizeof(resolvedEntry));
			resolvedEntry.path = resolvedName.asString();
			git_oid_cpy(&resolvedEntry.id, blob.oid());
			GIT_INDEX_ENTRY_STAGE_SET(&resolvedEntry, 0); // clears conflict in the entry
			return git_index_conflict_remove(index, conflictPath.c_str()) == 0 &&
				git_index_add(index, &resolvedEntry) == 0;
		}
	}
	return false;
}

void MergeFactory::putConflictData_(MLHelper& helper, const char* input, const git_index_entry* entry)
{
	std::string key = std::string(input) + "FileName";

	if (entry == NULL)
	{
		helper.putRule(key.c_str());
		helper.putSymbol("None");
		key = std::string(input) + "Blob";
		helper.putRule(key.c_str());
		helper.putSymbol("None");
		return;
	}
	helper.putRule(key.c_str(), entry->path);	

	key = std::string(input) + "Blob";
	helper.putRule(key.c_str(), entry->id, repo_);
}

bool MergeFactory::buildStrippedMergeSources_()
{
	if (!strippedMergeSources_.empty())
		return true;

	// drop duplicate heads, keeping the first one, so that the destination stays first
	GitLinkCommitDeque uniqueSources;
	for (GitLinkCommit& i : mergeSources_)
	{
		bool isDuplicate = false;
		for (GitLinkCommit& j : uniqueSources)
			isDuplicate = isDuplicate || git_oid_equal(i.oid(), j.oid());
		if (!isDuplicate)
			uniqueSources.push_back(i);
	}

	// if all of mergeSources_ are identical, succeed in the right way
	if (uniqueSources.size() == 1)
	{
		resultSuccess_ = true;
		git_oid_cpy(&resultOid_, uniqueSources.front().oid());
		return false; // do nothing more...we succeeded
	}

	for (GitLinkCommit& i : uniqueSources)
	{
		// whether i is an ancestor of any of the other heads
		bool isFFParent = false;
		for (GitLinkCommit& j : uniqueSources)
		{
			git_oid mergeBaseOid;
			if (&i == &j)
				continue;
			if (!git_merge_base(&mergeBaseOid, repo_.repo(), i.oid(), j.oid()))
				isFFParent = isFFParent || git_oid_equal(i.oid(), &mergeBaseOid);
			else
			{
				resultFailureType_ = "MergeNotAllowed";
				return false;
			}
		}
		if (!isFFParent || !allowFastForward_)
			strippedMergeSources_.push_back(i);
	}
	return true;
}

bool MergeFactory::destIsHead_() const
{
	if (dest_ == NULL)
		return false;
	MLExpr destExpr = argv_.part(3);
	if (!destExpr.isString())
		return false;
	const char* destName = destExpr.asString(); // lives as long as destExpr

	git_reference* head = NULL;
	git_reference* destRef = NULL;
	bool result = false;
	if (git_repository_head(&head, repo_.repo()) == 0)
	{
		if (strcmp(destName, "HEAD") == 0)
			result = true;
		else if (git_reference_dwim(&destRef, repo_.repo(), destName) == 0)
			result = (strcmp(git_reference_name(destRef), git_reference_name(head)) == 0);
	}
	git_reference_free(destRef);
	git_reference_free(head);
	return result;
}
