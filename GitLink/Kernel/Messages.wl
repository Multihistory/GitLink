(* ::Package:: *)

General::badrepo = "GitLink tried to access a repo which is invalid.";
General::badremote = "GitLink tried to access a remote which is invalid.";
GitAddRemote::badremotename = "GitAddRemote failed because the invalid remote name `1` was given.";
GitStatus::barerepo = "GitStatus was called on a bare repo.";
General::fetchfailed = "A git fetch operation failed with the error \"`1`\".";
General::noconnect = "The git remote failed to connect with the error \"`1`\".";
General::downloadfailed = "The git remote connected, but the download operation failed with the error \"`1`\".";
General::updatetipsfailed = "A git fetch or push failed to update the branch references with the error \"`1`\".";
General::badcommitish = "GitLink expected a valid commit specification.";
General::noparent = "GitLink failed to create a valid commit because the parent commit was invalid.";
General::noindex = "The operation failed because the git index could not be found.";
General::noworkingtree = "The operation failed because the git working tree could not be found.";
General::nomessage = "GitLink failed to create a valid commit because a log message was not provided.";
General::gitcommiterror = "A git commit failed.";
General::cantwritetree = "GitLink failed to write a tree.";
General::cantwriteindex = "GitLink failed to update the index.";
General::nodefaultusername = "GitLink failed to create a valid commit or tag because there is no default username. Configure a username in git by calling, e.g., 'git config --global user.name \"John Doe\"', and 'git config --global user.email \"johndoe@example.com\"'.";
GitPush::uploadfailed = "GitPush failed to upload its objects to the remote with the error \"`1`\".";
General::refnotpushed = "Git failed to push a reference with the message \"`1`\"";
GitCreateBranch::invalidspec = "GitCreateBranch failed to create a branch because it was given the invalid branch name \"`1`\".";
GitCreateBranch::refexists = "GitCreateBranch failed to create a branch because it was given the branch name \"`1`\", which already exists.";
GitCreateBranch::branchnotcreated = "GitCreateBranch failed with the error \"`1`\".";
General::nolocalbranch = "The operation failed because there is no local branch named \"`1`\".";
General::noremotebranch = "The operation failed because there is no remote branch named \"`1`\".";
GitSetUpstreamBranch::setupstreamfailed = "GitSetUpstreamBranch failed to set the upstream branch of \"`1`\" to \"`2`\".";
GitUpstreamBranch::upstreamfailed = "GitUpstreamBranch failed on the branch \"`1`\".";
General::invalidsource = "An invalid source was used for a merging operation.";
General::invaliddest = "An invalid destination was used for a merging operation.";
General::notree = "GitLink failed to create a valid commit because the tree was invalid.";
General::noblob = "The reference does not point to a git blob.";
General::noref = "The reference `2` does not point to an object in the repo `1`.";
General::nopath = "The path `1` was not found in the entities referenced by `2`.";
General::badsha = "A standard git SHA was expected.";
General::gitoperationfailed = "A git operation failed with the message \"`1`\".";
General::checkoutfailed = "A checkout failed with the message \"`1`\".";
GitWriteTree::badtreeentry = "GitWriteTree was given a bad tree specification.";
General::inconsistentrepos = "The operation failed because the given objects do not match the specified repo.";
General::mismatchedgitobj = "The git object does not match the repo specified for the operation.";
General::repoexists = "The operation failed because it would overwrite an existing repo.";
General::checkoutconflict = "The git checkout operation failed because it would lead to a conflict with the files presently in the working tree directory.";
General::badformat = "The git blob cannot be imported using the format \"`1`\".";
General::invalidarguments = "The function was given invalid arguments.";
General::nosrcdir = "The remote URL \"`1`\" does not exist or cannot be accessed for git operations.";
GitPull::detachedhead = "GitPull cannot be performed on a detached head.";
GitPull::noupstream = "GitPull failed to work because no upstream branch is defined for the `1`.";
General::noancfile = "GitLink could not determine an ancestor file for resolving conflicts while merging.";
General::noconfunc = "A git merge failed, and no conflict functions were found to address the failure.";
General::incompatexprs = "Encountered inconsistent heads `1` while attempting the \"ChooseBothArguments\" merge handler.";

(* remote *)
General::notowner = "GitLink can't open the repository at \"`1`\" because it is owned by another user. If you trust it, add it to git's safe.directory setting, e.g., with 'git config --global --add safe.directory <path>'.";

(* trees-index-refs *)
General::barerepo = "The operation cannot be performed on a bare repo.";

(* wolfram-language *)
GitClone::nocreate = "GitClone could not create the directory `1`.";
General::outsiderepo = "The path `1` is not in the working directory `2` of the repo, so it matches no files.";
GitMerge::nobranch = "GitMerge failed because there is no local branch named \"`1`\".";
GitMerge::hasconflicts = "The merge resulted in conflicts which could not be resolved.";
GitPull::badcommit = "GitPull expected a valid commit, but was given `1`.";
GitLink`Private`GitCheckoutFiles::refNotFound = "The reference \"`1`\" was not found.";
GitLink`Private`handleConflicts::invassoc = "A conflict function was given an invalid description of the conflict.";
GitLink`Private`handleConflicts::gitreadbloberr = "A conflict function could not read the conflicting versions of the file.";
GitLink`Private`handleConflicts::importerr = "A conflict function could not import the conflicting versions of the file.";
GitLink`Private`handleConflicts::conflict = "The \"ChooseBothArguments\" conflict function found an argument which was changed differently in both versions.";
GitLink`Private`handleConflicts::signednb = "Signed notebooks cannot be merged.";
GitLink`Private`handleConflicts::nbmergefail = "The \"StandardNotebookMerge\" conflict function could not merge the notebooks.";
GitLink`Private`handleConflicts::notinert = "The \"StandardNotebookMerge\" conflict function did not merge the notebooks, as reading one of them could run code in it: it has linear syntax (\\!) outside of strings, another way to write \\ or \\!, or (in a notebook containing \\!) a ? before a string or comment, or unbalanced quotes or comments.";
GitLink`Private`conflictHandler::unknownmergetype = "\"`1`\" is not a known conflict function.";

(* commits-merges *)
General::badsignature = "The value of the \"`1`\" option is not a valid signature. Use Automatic, the result of GitSignature, or an Association with string values for \"Name\" and \"Email\" and an optional DateObject for \"TimeStamp\".";

(* review fixes, C++ *)
GitReadBlob::linearsyntax = "GitReadBlob did not read the blob `1` as \"HeldExpressions\", as reading it could run code in it: it has linear syntax (\\!) outside of strings, another way to write \\ or \\!, or (in a blob containing \\!) a ? before a string or comment, or unbalanced quotes or comments.";
GitReadBlob::toolarge = "The blob `1` has `2` bytes, which is more than GitReadBlob can read (2147483647 bytes).";
GitMerge::inprogress = "GitMerge can't merge into the branch that is checked out while the repository's \"State\" is \"`1`\". Finish that operation first (e.g., commit a merge with GitCommit), or abort it (e.g., with git merge --abort).";

(* GitResetRepo *)
GitResetRepo::badmode = "`1` is not a reset mode. Use \"Soft\", \"Mixed\" or \"Hard\".";
GitResetRepo::unmerged = "A \"Soft\" reset can't be done in the middle of a merge, or while the index has conflicts. Use \"Mixed\" or \"Hard\" instead, or finish the merge first (e.g., commit it with GitCommit).";
GitResetRepo::notuptodate = "The \"Hard\" reset was not done, as it would overwrite changes to \"`1`\", a file marked as assume-unchanged (git reset --hard refuses this too). Clear the mark with 'git update-index --no-assume-unchanged' to see the changes, and commit or discard them first.";
GitResetRepo::sparse = "A \"`1`\" reset can't be done in a sparse checkout (where core.sparseCheckout is true, or index entries have the skip-worktree bit), as GitResetRepo can't keep the skip-worktree bits. Use git reset instead.";
(* As General::noindex and General::cantwriteindex, with the detail that GitResetRepo gives them *)
GitResetRepo::noindex = "GitResetRepo failed to read the index with the error \"`1`\".";
GitResetRepo::cantwriteindex = "GitResetRepo failed to update the index with the error \"`1`\".";
