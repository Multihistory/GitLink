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
#include "GitTree.h"

#include "Message.h"
#include "MLHelper.h"

typedef std::unordered_map<std::string, git_tree_entry*> TreeEntryMap;

static bool git_tree_entry_equal(const git_tree_entry* a, const git_tree_entry* b)
{
	return git_oid_equal(git_tree_entry_id(a), git_tree_entry_id(b)) && 
		git_tree_entry_type(a) == git_tree_entry_type(b) &&
		git_tree_entry_filemode(a) == git_tree_entry_filemode(b);
}



GitTree::GitTree(const GitLinkRepository& repo, git_index* index)
	: repo_(repo.key())
{
	// fails, e.g., if the index has conflicts
	if (git_index_write_tree_to(&oid_, index, repo.repo()) != 0)
		errCode_ = Message::CantWriteTree;
	else if (git_tree_lookup(&tree_, repo.repo(), &oid_) != 0)
		errCode_ = Message::NoTree;
}

GitTree::GitTree(const GitLinkRepository& repo, const char* reference)
	: repo_(repo.key())
	, tree_(GitLinkCommit(repo, reference).copyTree())
{
	if (tree_ == NULL)
	{
		GitLinkCommit commit = GitLinkCommit(repo, reference);
		propagateError(commit);
	}
}

GitTree::GitTree(const MLExpr& expr)
	: repo_(expr)
{
	MLExpr e = expr;

	if (e.testSymbol("Automatic") && repo_.isValid())
	{
		git_index* index;
		if (!git_repository_index(&index, repo_.repo()))
		{
			if (!git_index_write_tree(&oid_, index))
				git_tree_lookup(&tree_, repo_.repo(), &oid_);

			git_index_free(index);
		}
		return;
	}
	if (e.testHead("GitObject") && e.length() == 2 && e.part(1).isString())
		e = e.part(1);
	if (!repo_.isValid())
		propagateError(repo_);
	else if (e.isString())
	{
		const char* sha = e.asString();
		if (git_oid_fromstr(&oid_, sha) != 0)
			errCode_ = Message::BadSHA;
		else if (git_tree_lookup(&tree_, repo_.repo(), &oid_) != 0)
			errCode_ = Message::NoTree;
	}
}

GitTree::~GitTree()
{
	if (tree_)
		git_tree_free(tree_);
}

void GitTree::write(MLINK lnk) const
{
	MLHelper helper(lnk);
	if (tree_ != NULL)
		helper.putGitObject(oid_, repo_);
	else
		helper.putSymbol("$Failed");
}

bool GitTree::writeContents(MLINK lnk, int depth) const
{
	if (tree_ == NULL)
		return false;

	// Collect the entries first, so that nothing is written if a subtree can't be read.
	MLExpr contents;
	int result;
	{
		MLHelper helper(MLLinkEnvironment(lnk), contents);
		helper_ = &helper;
		helper.beginList();

		depth_ = depth;
		root_.clear();
		result = git_tree_walk(tree_, GIT_TREEWALK_PRE, GitTree::writeTreeEntry_, (void*)this);
		depth_ = 1;
		helper_ = NULL;
	}
	if (result < 0)
		return false;
	contents.putToLink(lnk);
	return true;
}

int GitTree::writeTreeEntry_(const char* root, const git_tree_entry* entry, void* payload)
{
	const GitTree* tree = (const GitTree*) payload;
	MLHelper* helper = tree->helper_;

	// Expand out subtrees if requested
	// git_tree_walk() would do this for us automatically if we returned 0 from this
	// callback.  But the problem is that we wouldn't know when we were done expanding
	// a tree, so we can't track depth.  I.e., one could implement depth == 1 or depth == MAX_INT,
	// but depth == 2 would be very challenging.  So, instead, we just create a new tree walker
	// on the subtree.
	if (tree->depth_ > 1 && git_tree_entry_type(entry) == GIT_OBJECT_TREE)
	{
		// A missing subtree (e.g., in a corrupt or partial clone) aborts the walk.
		git_tree* subtree = NULL;
		if (git_tree_lookup(&subtree, tree->repo_.repo(), git_tree_entry_id(entry)) != 0)
			return -1;
		size_t oldRootSize = tree->root_.size();
		if (!tree->root_.empty())
			tree->root_ += '/';
		tree->root_ += git_tree_entry_name(entry);
		tree->depth_--;
		int result = git_tree_walk(subtree, GIT_TREEWALK_PRE, GitTree::writeTreeEntry_, payload);
		tree->depth_++;
		git_tree_free(subtree);
		tree->root_.resize(oldRootSize);
		return (result < 0) ? result : 1;
	}

	helper->beginFunction("Association");

	helper->putRule("Type");
	if (strcmp(OtypeToString(git_tree_entry_type(entry)), "None") == 0)
		helper->putSymbol("None");
	else
		helper->putString(OtypeToString(git_tree_entry_type(entry)));

	helper->putRule("Object", *git_tree_entry_id(entry), tree->repo_);

	helper->putRule("Root");
	helper->putString(tree->root_);

	helper->putRule("Name");
	helper->putString(git_tree_entry_name(entry));

	helper->putRule("FileMode");
	switch (git_tree_entry_filemode(entry))
	{
		case GIT_FILEMODE_TREE:				helper->putString("Tree");		break;
		case GIT_FILEMODE_BLOB:				helper->putString("Blob");		break;
		case GIT_FILEMODE_BLOB_EXECUTABLE:	helper->putString("BlobExecutable");	break;
		case GIT_FILEMODE_LINK:				helper->putString("Link");		break;
		case GIT_FILEMODE_COMMIT:			helper->putString("Commit");	break;
		default:							helper->putString("Unknown");	break;
	}

	helper->endFunction();
	return 1;
}

bool GitTree::getDiffPaths(const GitTree& theirTree, PathSet& files) const
{
	TreeEntryMap ourTreeEntries;
	TreeEntryMap theirTreeEntries;

	files.clear();
	if (tree_ == NULL || theirTree.tree_ == NULL)
		return false;
	// Walk both trees even if one fails, so that the paths found in the parts which could be read are given.
	bool success = (git_tree_walk(tree_, GIT_TREEWALK_PRE, GitTree::addTreeEntryToMap_, (void*) &ourTreeEntries) == 0);
	if (git_tree_walk(theirTree.tree_, GIT_TREEWALK_PRE, GitTree::addTreeEntryToMap_, (void*) &theirTreeEntries) != 0)
		success = false;

	for (auto& entry : ourTreeEntries)
	{
		const std::string& path = entry.first;
		if (theirTreeEntries.count(path) && git_tree_entry_equal(entry.second, theirTreeEntries[path]))
		{
			git_tree_entry_free(theirTreeEntries[path]);
			theirTreeEntries[path] = NULL;
		}
		else
			files.insert(path);
		git_tree_entry_free(entry.second);
		entry.second = NULL;
	}

	for (auto& entry : theirTreeEntries)
	{
		if (entry.second != NULL)
		{
			files.insert(entry.first);
			git_tree_entry_free(entry.second);
			entry.second = NULL;
		}
	}

	// Older libgit2 versions needed the parent directories of files which are only on one side of the
	// diff, too, for checking out with GIT_CHECKOUT_DISABLE_PATHSPEC_MATCH. libgit2 1.9 doesn't.

	return success;
}

PathSet GitTree::getDiffPaths(const GitTree& theirTree) const
{
	PathSet files;
	getDiffPaths(theirTree, files);
	return files;
}

int GitTree::addTreeEntryToMap_(const char* root, const git_tree_entry* entry, void* payload)
{
	TreeEntryMap* map = (TreeEntryMap*) payload;

	if (git_tree_entry_type(entry) == GIT_OBJECT_TREE)
		return 0;

	std::string path(root);
	if (!path.empty() && path.back() != '/')
		path += "/";
	path += git_tree_entry_name(entry);

	git_tree_entry* dupEntry = NULL;
	if (git_tree_entry_dup(&dupEntry, entry) != 0)
		return -1;

	(*map)[path] = dupEntry;
	return 0;
}

int GitTree::resetIndexToTreeEntry(git_index* index, const char* filename) const
{
	// Without a tree (HEAD is unborn), resetting a path means removing it from the index.
	if (tree_ == NULL)
		return git_index_remove_bypath(index, filename);

	// First, see if the file exists in the tree.  If not, remove it from the index
	git_tree_entry* treeEntry = NULL;
	int result = git_tree_entry_bypath(&treeEntry, tree_, filename);
	if (result == GIT_ENOTFOUND)
	{
		git_error_clear();
		return git_index_remove_bypath(index, filename);
	}
	else if (result != 0)
		return result;

	// A directory in the tree can't be an index entry. Its files are reset separately (they are candidates, too,
	// because they differ between HEAD and the index).
	if (git_tree_entry_type(treeEntry) == GIT_OBJECT_TREE)
	{
		git_tree_entry_free(treeEntry);
		return git_index_remove_bypath(index, filename);
	}

	// Leave the stat data zero, so that the working tree file is rehashed when it's compared with the entry.
	git_index_entry newIndexEntry;
	memset((void*)&newIndexEntry, 0, sizeof(newIndexEntry));
	newIndexEntry.path = filename;
	if (strlen(filename) > GIT_INDEX_ENTRY_NAMEMASK)
		newIndexEntry.flags = GIT_INDEX_ENTRY_NAMEMASK;
	else
		newIndexEntry.flags |= (GIT_INDEX_ENTRY_NAMEMASK & strlen(filename));

	// Copy to relevant fields of index entry from tree
	newIndexEntry.mode = git_tree_entry_filemode_raw(treeEntry);
	git_oid_cpy(&newIndexEntry.id, git_tree_entry_id(treeEntry));
	GIT_INDEX_ENTRY_STAGE_SET(&newIndexEntry, 0);

	// git_index_add() only replaces the stage 0 entry, so remove the entries of a conflict first.
	result = git_index_conflict_remove(index, filename);
	if (result == GIT_ENOTFOUND)
	{
		git_error_clear();
		result = 0;
	}
	if (result == 0)
		result = git_index_add(index, &newIndexEntry);

	git_tree_entry_free(treeEntry);

	return result;
}
