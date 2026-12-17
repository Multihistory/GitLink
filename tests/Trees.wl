(* ::Package:: *)

BeginTestSection["Trees"]


(* ::Text:: *)
(*Trees, blobs, the index (GitAdd, GitReset, GitStatus) and references (ToGitObject, GitMoveBranch, GitCreateTag).*)
(*Each test makes its own repos under $TreesTestRoot.*)


Needs["GitLink`"];
$TestRepos = FileNameJoin[{If[StringQ[$GitLinkTestDirectory], $GitLinkTestDirectory, NotebookDirectory[]], "repos"}];
$TreesTestRoot = FileNameJoin[{$TemporaryDirectory, "trees-index-refs-tests"}];
Quiet[DeleteDirectory[$TreesTestRoot, DeleteContents->True]];
CreateDirectory[$TreesTestRoot];
$treesTestRepos = {};

newRepo[name_String, opts___] := Module[{repo = GitInit[FileNameJoin[{$TreesTestRoot, name}], opts]},
	AppendTo[$treesTestRepos, repo];
	repo];
(* closes and opens the repo again, so that nothing cached in memory is used *)
reopenRepo[repo_GitRepo] := Module[{dir = repo["WorkingDirectory"]},
	GitClose[repo];
	With[{new = GitOpen[dir]}, AppendTo[$treesTestRepos, new]; new]];
repoFile[repo_GitRepo, path__String] := FileNameJoin[{repo["WorkingDirectory"], path}];
writeFile[repo_GitRepo, path__String, contents_String] := Module[{file = repoFile[repo, path]},
	Quiet[CreateDirectory[DirectoryName[file], CreateIntermediateDirectories->True]];
	Export[file, contents, "Text"]];
readFile[repo_GitRepo, path__String] := Import[repoFile[repo, path], "Text"];
(* a repo with one commit containing a.txt, dir/s.txt and dir/sub/t.txt *)
nestedRepo[name_String] := Module[{repo = newRepo[name]},
	writeFile[repo, "a.txt", "a"];
	writeFile[repo, "dir", "s.txt", "s"];
	writeFile[repo, "dir", "sub", "t.txt", "t"];
	GitAdd[repo, All];
	GitCommit[repo, "nested"];
	repo];
(* the arguments of the messages issued while evaluating expr *)
SetAttributes[messageArguments, HoldFirst];
messageArguments[expr_] := Module[{args = {}},
	Internal`HandlerBlock[{"Message", Function[msg, If[Last[msg],
		args = Join[args, Cases[msg, HoldPattern[Message[_, a___]] :> {a}, {1}]]]]},
		expr];
	args];


(* ::Subsection:: *)
(*GitReset*)


(* ::Text:: *)
(*In a repo without commits, a reset unstages the file (this crashed the kernel).*)


VerificationTest[
	repo = newRepo["reset-unborn"];
	writeFile[repo, "a.txt", "a"];
	{GitAdd[repo, "a.txt"], GitReset[repo, "a.txt"], Values[GitStatus[repo][[{"New", "IndexNew"}]]]}
	,
	{{"a.txt"}, {"a.txt"}, {{"a.txt"}, {}}}
	,
	TestID->"trees-index-refs-reset-unborn"
]


(* ::Text:: *)
(*Reset a file which is a directory in HEAD (this used an uninitialized blob and crashed the kernel).*)


VerificationTest[
	repo = nestedRepo["reset-dir-to-file"];
	DeleteDirectory[repoFile[repo, "dir", "sub"], DeleteContents->True];
	writeFile[repo, "dir", "sub", "replaced"];
	GitAdd[repo, FileNameJoin[{"dir", "sub"}]];
	{
		Values[GitStatus[repo][[{"IndexNew", "IndexDeleted"}]]],
		Sort[GitReset[repo, FileNameJoin[{"dir", "sub"}]]],
		Values[GitStatus[repo][[{"New", "Deleted", "IndexNew", "IndexDeleted"}]]]
	}
	,
	{
		{{FileNameJoin[{"dir", "sub"}]}, {FileNameJoin[{"dir", "sub", "t.txt"}]}},
		Sort[{FileNameJoin[{"dir", "sub"}], FileNameJoin[{"dir", "sub", "t.txt"}]}],
		{{FileNameJoin[{"dir", "sub"}]}, {FileNameJoin[{"dir", "sub", "t.txt"}]}, {}, {}}
	}
	,
	TestID->"trees-index-refs-reset-dir-to-file"
]


(* ::Text:: *)
(*Make a conflict in c.txt by cherry-picking a commit which changes it differently.*)


conflictedRepo[name_String] := Module[{repo = newRepo[name], base, theirs},
	writeFile[repo, "c.txt", "base"];
	writeFile[repo, "z.txt", "z"];
	GitAdd[repo, All];
	base = GitCommit[repo, "base"];
	writeFile[repo, "c.txt", "theirs"];
	GitAdd[repo, "c.txt"];
	theirs = GitCommit[repo, "theirs"];
	GitMoveBranch["master", base];
	GitLink`Private`GitCheckoutFiles[repo, "HEAD", "CheckoutStrategy"->"Force"];
	writeFile[repo, "c.txt", "ours"];
	GitAdd[repo, "c.txt"];
	GitCommit[repo, "ours"];
	GitCherryPick[repo, theirs, "master"];
	repo];


(* ::Text:: *)
(*Conflicted files are listed under "Conflicted", which is only present when there are conflicts.*)


VerificationTest[
	repo = conflictedRepo["status-conflicted"];
	{GitStatus[repo], KeyExistsQ[GitStatus[repo, "DetectRenames"->True], "Conflicted"]}
	,
	{
		<|"New"->{}, "Modified"->{}, "Deleted"->{}, "TypeChange"->{},
			"IndexNew"->{}, "IndexModified"->{}, "IndexDeleted"->{}, "IndexTypeChange"->{}, "Conflicted"->{"c.txt"}|>,
		True
	}
	,
	TestID->"trees-index-refs-status-conflicted"
]


(* ::Text:: *)
(*Resetting a conflicted file removes the conflict (it used to leave the conflict next to the new entry).*)


VerificationTest[
	repo = conflictedRepo["reset-conflicted"];
	{
		Length[GitProperties[repo, "Conflicts"]],
		GitReset[repo, "c.txt"],
		GitProperties[repo, "Conflicts"],
		GitStatus[repo],
		repo = reopenRepo[repo];
		GitProperties[repo, "Conflicts"],
		GitStatus[repo]
	}
	,
	{
		1,
		{"c.txt"},
		{},
		<|"New"->{}, "Modified"->{"c.txt"}, "Deleted"->{}, "TypeChange"->{},
			"IndexNew"->{}, "IndexModified"->{}, "IndexDeleted"->{}, "IndexTypeChange"->{}|>,
		{},
		<|"New"->{}, "Modified"->{"c.txt"}, "Deleted"->{}, "TypeChange"->{},
			"IndexNew"->{}, "IndexModified"->{}, "IndexDeleted"->{}, "IndexTypeChange"->{}|>
	}
	,
	TestID->"trees-index-refs-reset-conflicted"
]


(* ::Subsection:: *)
(*GitAdd*)


VerificationTest[
	repo = nestedRepo["add-file-in-new-dir"];
	writeFile[repo, "newdir", "deeper", "x.txt", "x"];
	writeFile[repo, "newdir", "y.txt", "y"];
	{
		GitAdd[repo, FileNameJoin[{"newdir", "deeper", "x.txt"}]],
		Values[GitStatus[repo][[{"New", "IndexNew"}]]]
	}
	,
	{
		{FileNameJoin[{"newdir", "deeper", "x.txt"}]},
		{{FileNameJoin[{"newdir", "y.txt"}]}, {FileNameJoin[{"newdir", "deeper", "x.txt"}]}}
	}
	,
	TestID->"trees-index-refs-add-file-in-new-dir"
]


(* ::Text:: *)
(*With "Force", files in ignored directories can be added. GitStatus still lists the ignored directory.*)


VerificationTest[
	repo = nestedRepo["add-ignored-dir"];
	writeFile[repo, ".gitignore", "build/\n"];
	writeFile[repo, "build", "x.o", "x"];
	writeFile[repo, "build", "y.o", "y"];
	{
		GitStatus[repo, "IncludeIgnored"->True]["Ignored"],
		GitAdd[repo, FileNameJoin[{"build", "x.o"}]],
		GitAdd[repo, FileNameJoin[{"build", "x.o"}], "Force"->True],
		Sort[GitAdd[repo, "build", "Force"->True]],
		GitStatus[repo]["IndexNew"]
	}
	,
	{
		{"build" <> $PathnameSeparator},
		{},
		{FileNameJoin[{"build", "x.o"}]},
		{FileNameJoin[{"build", "x.o"}], FileNameJoin[{"build", "y.o"}]},
		{FileNameJoin[{"build", "x.o"}], FileNameJoin[{"build", "y.o"}]}
	}
	,
	TestID->"trees-index-refs-add-ignored-dir"
]


(* ::Text:: *)
(*With "Force", only the ignored files matching the path are added, also with wildcards.*)


VerificationTest[
	repo = nestedRepo["add-force-pathspec"];
	writeFile[repo, ".gitignore", "build/\n*.log\n"];
	writeFile[repo, "build", "x.o", "x"];
	writeFile[repo, "build", "sub", "y.o", "y"];
	writeFile[repo, "build", "z.log", "z"];
	writeFile[repo, "a.log", "a"];
	writeFile[repo, "dir", "b.log", "b"];
	{
		GitAdd[repo, "*.log"],
		GitAdd[repo, FileNameJoin[{"dir", "b.log"}], "Force"->True],
		Sort[GitAdd[repo, "*.o", "Force"->True]],
		Sort[GitAdd[repo, "*.log", "Force"->True]],
		Sort[GitStatus[repo]["IndexNew"]]
	}
	,
	{
		{},
		{FileNameJoin[{"dir", "b.log"}]},
		Sort[{FileNameJoin[{"build", "x.o"}], FileNameJoin[{"build", "sub", "y.o"}]}],
		Sort[{"a.log", FileNameJoin[{"build", "z.log"}], FileNameJoin[{"dir", "b.log"}]}],
		Sort[{"a.log", FileNameJoin[{"build", "x.o"}], FileNameJoin[{"build", "sub", "y.o"}],
			FileNameJoin[{"build", "z.log"}], FileNameJoin[{"dir", "b.log"}]}]
	}
	,
	TestID->"trees-index-refs-add-force-pathspec"
]


(* ::Text:: *)
(*A path which can't be added is reported even if later paths succeed, and the paths which were added are written to the index. libgit2 refuses "git~1" (the NTFS short name of .git); creating that file is only safe outside Windows.*)


If[$OperatingSystem =!= "Windows",
VerificationTest[
	repo = newRepo["add-first-error"];
	With[{stream = OpenAppend[FileNameJoin[{repo["GitDirectory"], "config"}]]},
		WriteString[stream, "[core]\n\tprotectNTFS = true\n"];
		Close[stream]];
	repo = reopenRepo[repo];
	writeFile[repo, "m1.txt", "m"];
	writeFile[repo, "git~1", "bad"];
	writeFile[repo, "m2.txt", "m"];
	{
		messageArguments[GitAdd[repo, All]],
		GitStatus[reopenRepo[repo]][[{"New", "IndexNew"}]]
	}
	,
	{
		{{"invalid path: 'git~1'"}},
		<|"New"->{"git~1"}, "IndexNew"->{"m1.txt", "m2.txt"}|>
	}
	,
	{GitAdd::gitoperationfailed}
	,
	TestID->"trees-index-refs-add-first-error"
]]


VerificationTest[
	repo = newRepo["add-bare", "Bare"->True];
	{GitAdd[repo, "x"], FileExistsQ[FileNameJoin[{repo["GitDirectory"], "index"}]]}
	,
	{{}, False}
	,
	{GitAdd::barerepo}
	,
	TestID->"trees-index-refs-add-bare"
]


(* ::Text:: *)
(*GitStatus says why it fails (it returned $Failed silently).*)


VerificationTest[
	repo = newRepo["status-bare", "Bare"->True];
	GitStatus[repo]
	,
	$Failed
	,
	{GitStatus::barerepo}
	,
	TestID->"trees-index-refs-status-bare"
]


(* ::Subsection:: *)
(*A locked index*)


(* ::Text:: *)
(*GitStatus works while another process holds index.lock, even if it would refresh the index (it failed before).*)


VerificationTest[
	repo = nestedRepo["status-index-lock"];
	SetFileDate[repoFile[repo, "a.txt"], DateObject[{2001, 1, 1, 0, 0, 0}]];
	writeFile[repo, ".git", "index.lock", ""];
	GitStatus[repo]
	,
	<|"New"->{}, "Modified"->{}, "Deleted"->{}, "TypeChange"->{},
		"IndexNew"->{}, "IndexModified"->{}, "IndexDeleted"->{}, "IndexTypeChange"->{}|>
	,
	TestID->"trees-index-refs-status-index-lock"
]


(* ::Text:: *)
(*GitAdd fails, and doesn't leave the file in the cached index.*)


VerificationTest[
	repo = nestedRepo["add-index-lock"];
	writeFile[repo, ".git", "index.lock", ""];
	writeFile[repo, "b.txt", "b"];
	{
		GitAdd[repo, "b.txt"],
		Values[GitStatus[repo][[{"New", "IndexNew"}]]],
		DeleteFile[repoFile[repo, ".git", "index.lock"]];
		GitAdd[repo, "b.txt"],
		Values[GitStatus[reopenRepo[repo]][[{"New", "IndexNew"}]]]
	}
	,
	{{}, {{"b.txt"}, {}}, {"b.txt"}, {{}, {"b.txt"}}}
	,
	{GitAdd::cantwriteindex}
	,
	TestID->"trees-index-refs-add-index-lock"
]


(* ::Subsection:: *)
(*GitCheckoutReference*)


branchWithNewDirRepo[name_String] := Module[{repo = nestedRepo[name]},
	GitCreateBranch[repo, "b"];
	GitCheckoutReference[repo, "b"];
	writeFile[repo, "newdir", "file.txt", "BRANCH"];
	writeFile[repo, "newdir", "deeper", "x.txt", "X"];
	GitAdd[repo, "newdir"];
	GitCommit[repo, "add newdir"];
	GitCheckoutReference[repo, "master"];
	repo];


(* ::Text:: *)
(*An untracked file in a new directory conflicts with a branch which adds it (it was silently overwritten).*)


VerificationTest[
	repo = branchWithNewDirRepo["checkout-untracked-dir"];
	writeFile[repo, "newdir", "file.txt", "PRECIOUS"];
	{
		GitStatus[repo]["New"],
		GitCheckoutReference[repo, "b"],
		readFile[repo, "newdir", "file.txt"],
		GitProperties[repo, "HeadBranch"]
	}
	,
	{{"newdir" <> $PathnameSeparator}, $Failed, "PRECIOUS", "master"}
	,
	{GitCheckoutReference::checkoutconflict}
	,
	TestID->"trees-index-refs-checkout-untracked-dir"
]


(* ::Text:: *)
(*An untracked file at a path in a new directory which the branch doesn't add doesn't conflict, and is kept.*)


VerificationTest[
	repo = branchWithNewDirRepo["checkout-untracked-dir-other-file"];
	writeFile[repo, "newdir", "notes.txt", "NOTES"];
	{
		GitStatus[repo]["New"],
		GitSHA[GitCheckoutReference[repo, "b"]] === GitSHA[repo, "b"],
		readFile[repo, "newdir", "notes.txt"],
		readFile[repo, "newdir", "file.txt"],
		GitStatus[repo]["New"]
	}
	,
	{{"newdir" <> $PathnameSeparator}, True, "NOTES", "BRANCH", {FileNameJoin[{"newdir", "notes.txt"}]}}
	,
	TestID->"trees-index-refs-checkout-untracked-dir-other-file"
]


(* ::Text:: *)
(*An untracked file in a new directory where the branch adds a directory conflicts.*)


VerificationTest[
	repo = branchWithNewDirRepo["checkout-untracked-dir-file-for-dir"];
	writeFile[repo, "newdir", "deeper", "PRECIOUS"];
	{
		GitStatus[repo]["New"],
		GitCheckoutReference[repo, "b"],
		readFile[repo, "newdir", "deeper"],
		GitProperties[repo, "HeadBranch"]
	}
	,
	{{"newdir" <> $PathnameSeparator}, $Failed, "PRECIOUS", "master"}
	,
	{GitCheckoutReference::checkoutconflict}
	,
	TestID->"trees-index-refs-checkout-untracked-dir-file-for-dir"
]


(* ::Text:: *)
(*An untracked or a staged file where the branch adds a directory conflicts (it was deleted).*)


VerificationTest[
	repo = branchWithNewDirRepo["checkout-untracked-file-for-dir"];
	writeFile[repo, "newdir", "PRECIOUS"];
	{
		GitStatus[repo]["New"],
		GitCheckoutReference[repo, "b"],
		readFile[repo, "newdir"],
		GitProperties[repo, "HeadBranch"]
	}
	,
	{{"newdir"}, $Failed, "PRECIOUS", "master"}
	,
	{GitCheckoutReference::checkoutconflict}
	,
	TestID->"trees-index-refs-checkout-untracked-file-for-dir"
]


VerificationTest[
	repo = branchWithNewDirRepo["checkout-staged-file-for-dir"];
	writeFile[repo, "newdir", "PRECIOUS"];
	{
		GitAdd[repo, "newdir"],
		GitCheckoutReference[repo, "b"],
		readFile[repo, "newdir"],
		GitProperties[repo, "HeadBranch"],
		GitStatus[repo]["IndexNew"]
	}
	,
	{{"newdir"}, $Failed, "PRECIOUS", "master", {"newdir"}}
	,
	{GitCheckoutReference::checkoutconflict}
	,
	TestID->"trees-index-refs-checkout-staged-file-for-dir"
]


(* ::Text:: *)
(*An untracked file in a directory which the branch replaces with a file conflicts (it was deleted).*)


VerificationTest[
	repo = nestedRepo["checkout-untracked-in-dir-for-file"];
	GitCreateBranch[repo, "b"];
	GitCheckoutReference[repo, "b"];
	DeleteDirectory[repoFile[repo, "dir", "sub"], DeleteContents->True];
	writeFile[repo, "dir", "sub", "file on b"];
	GitAdd[repo, FileNameJoin[{"dir", "sub"}]];
	GitCommit[repo, "dir/sub is a file"];
	GitCheckoutReference[repo, "master"];
	writeFile[repo, "dir", "sub", "u.txt", "PRECIOUS"];
	{
		GitStatus[repo]["New"],
		GitCheckoutReference[repo, "b"],
		readFile[repo, "dir", "sub", "u.txt"],
		GitProperties[repo, "HeadBranch"]
	}
	,
	{{FileNameJoin[{"dir", "sub", "u.txt"}]}, $Failed, "PRECIOUS", "master"}
	,
	{GitCheckoutReference::checkoutconflict}
	,
	TestID->"trees-index-refs-checkout-untracked-in-dir-for-file"
]


(* ::Text:: *)
(*Checking out branches which add and remove nested directories*)


VerificationTest[
	repo = branchWithNewDirRepo["checkout-nested-dirs"];
	{
		DirectoryQ[repoFile[repo, "newdir"]],
		GitSHA[GitCheckoutReference[repo, "b"]] === GitSHA[repo, "b"],
		readFile[repo, "newdir", "deeper", "x.txt"],
		GitSHA[GitCheckoutReference[repo, "master"]] === GitSHA[repo, "master"],
		DirectoryQ[repoFile[repo, "newdir"]],
		Sort[GitLink`Private`gitDiffTrees[
			GitProperties[ToGitObject[repo, "master"], "Tree"], GitProperties[ToGitObject[repo, "b"], "Tree"]]]
	}
	,
	{False, True, "X", True, False, {"newdir/deeper/x.txt", "newdir/file.txt"}}
	,
	TestID->"trees-index-refs-checkout-nested-dirs"
]


(* ::Text:: *)
(*A branch whose tree can't be read completely (a subtree object is missing) isn't checked out: HEAD and the working tree are left alone (the files which could be read were checked out, and HEAD was moved). Loose objects are read-only, which keeps Windows from deleting them.*)


If[$OperatingSystem =!= "Windows",
VerificationTest[
	repo = nestedRepo["checkout-missing-subtree"];
	GitCreateBranch[repo, "b"];
	GitCheckoutReference[repo, "b"];
	writeFile[repo, "a.txt", "a on b"];
	writeFile[repo, "newdir", "sub", "n.txt", "n"];
	GitAdd[repo, All];
	GitCommit[repo, "change a.txt and add newdir"];
	GitCheckoutReference[repo, "master"];
	subtreeSHA = GitSHA[ToGitObject[repo, "b:newdir/sub"]];
	DeleteFile[FileNameJoin[{repo["GitDirectory"], "objects", StringTake[subtreeSHA, 2], StringDrop[subtreeSHA, 2]}]];
	repo = reopenRepo[repo];
	head = GitSHA[repo, "HEAD"];
	args = messageArguments[result = GitCheckoutReference[repo, "b"]];
	{
		result,
		MatchQ[args, {{_String?(StringContainsQ[#, subtreeSHA]&)}}],
		GitProperties[repo, "HeadBranch"],
		GitSHA[repo, "HEAD"] === head,
		readFile[repo, "a.txt"],
		FileExistsQ[repoFile[repo, "newdir"]],
		Flatten[Values[GitStatus[repo]]]
	}
	,
	{$Failed, True, "master", True, "a", False, {}}
	,
	{GitCheckoutReference::checkoutfailed}
	,
	TestID->"trees-index-refs-checkout-missing-subtree"
]]


(* ::Text:: *)
(*An abort while the changed files are compared with the status doesn't let the (forced) checkout go ahead: it overwrote local changes and moved HEAD. On macOS and Windows, the comparison converts every file name with ToLowerCase in the kernel; the second call for a.txt is the one for the file that the branch changes. (Elsewhere, there's no such call, and the checkout fails with a conflict.)*)


VerificationTest[
	repo = nestedRepo["checkout-abort"];
	GitCreateBranch[repo, "b"];
	GitCheckoutReference[repo, "b"];
	writeFile[repo, "a.txt", "a on b"];
	GitAdd[repo, "a.txt"];
	GitCommit[repo, "change a.txt"];
	GitCheckoutReference[repo, "master"];
	writeFile[repo, "a.txt", "LOCAL WORK"];
	lowerCaseCalls = 0;
	result = Internal`InheritedBlock[{ToLowerCase},
		Unprotect[ToLowerCase];
		ToLowerCase[s_String] /; s === "a.txt" && ++lowerCaseCalls == 2 := Abort[];
		CheckAbort[Quiet[GitCheckoutReference[repo, "b"], GitCheckoutReference::checkoutconflict], $Aborted]];
	{
		MemberQ[{$Aborted, $Failed}, result],
		GitProperties[repo, "HeadBranch"],
		readFile[repo, "a.txt"],
		GitStatus[repo]["Modified"]
	}
	,
	{True, "master", "LOCAL WORK", {"a.txt"}}
	,
	TestID->"trees-index-refs-checkout-abort"
]


(* ::Subsection:: *)
(*GitExpandTree and GitWriteTree*)


VerificationTest[
	repo = nestedRepo["expand-tree-depth"];
	tree = GitProperties[ToGitObject[repo, "HEAD"], "Tree"];
	{
		{#["Root"], #["Name"], #["Type"]}& /@ GitExpandTree[tree],
		{#["Root"], #["Name"], #["Type"]}& /@ GitExpandTree[tree, 2],
		{#["Root"], #["Name"], #["Type"]}& /@ GitExpandTree[tree, Infinity],
		GitExpandTree[tree, 2^40] === GitExpandTree[tree, Infinity],
		GitExpandTree[tree, -1] === GitExpandTree[tree, 0] === GitExpandTree[tree]
	}
	,
	{
		{{"", "a.txt", "Blob"}, {"", "dir", "Tree"}},
		{{"", "a.txt", "Blob"}, {"dir", "s.txt", "Blob"}, {"dir", "sub", "Tree"}},
		{{"", "a.txt", "Blob"}, {"dir", "s.txt", "Blob"}, {"dir/sub", "t.txt", "Blob"}},
		True,
		True
	}
	,
	TestID->"trees-index-refs-expand-tree-depth"
]


(* ::Text:: *)
(*A missing subtree gives $Failed (this crashed the kernel). Loose objects are read-only, which keeps Windows from deleting them.*)


If[$OperatingSystem =!= "Windows",
VerificationTest[
	repo = nestedRepo["expand-tree-missing"];
	treeSHA = GitSHA[GitProperties[ToGitObject[repo, "HEAD"], "Tree"]];
	subtreeSHA = GitSHA[ToGitObject[repo, "HEAD:dir/sub"]];
	DeleteFile[FileNameJoin[{repo["GitDirectory"], "objects", StringTake[subtreeSHA, 2], StringDrop[subtreeSHA, 2]}]];
	repo = reopenRepo[repo];
	tree = ToGitObject[repo, treeSHA];
	{Length[GitExpandTree[tree, 2]], GitExpandTree[tree, Infinity], GitReadBlob[ToGitObject[repo, "HEAD:a.txt"]]}
	,
	{3, $Failed, "a"}
	,
	{GitExpandTree::gitoperationfailed}
	,
	TestID->"trees-index-refs-expand-tree-missing"
]]


(* ::Text:: *)
(*A tree with a submodule (a "Commit" entry) can be written back.*)


VerificationTest[
	repo = nestedRepo["write-tree-gitlink"];
	commit = ToGitObject[repo, "HEAD"];
	entries = Append[GitExpandTree[GitProperties[commit, "Tree"]],
		<|"Object"->commit, "Name"->"submodule", "FileMode"->"Commit"|>];
	tree = GitWriteTree[entries];
	expanded = GitExpandTree[tree];
	{
		{#["Name"], #["Type"], #["FileMode"]}& /@ expanded,
		GitWriteTree[expanded] === tree,
		GitWriteTree[Dataset[expanded]] === tree
	}
	,
	{{{"a.txt", "Blob", "Blob"}, {"dir", "Tree", "Tree"}, {"submodule", "Commit", "Commit"}}, True, True}
	,
	TestID->"trees-index-refs-write-tree-gitlink"
]


VerificationTest[
	repo = nestedRepo["write-tree-duplicate"];
	entries = GitExpandTree[GitProperties[ToGitObject[repo, "HEAD"], "Tree"]];
	GitWriteTree[Join[entries, entries]]
	,
	$Failed
	,
	{GitWriteTree::badtreeentry}
	,
	TestID->"trees-index-refs-write-tree-duplicate"
]


VerificationTest[
	repo = nestedRepo["write-tree-bad-sha"];
	GitWriteTree[{<|"Object"->GitObject["not a sha", repo], "Name"->"x", "FileMode"->"Blob"|>}]
	,
	$Failed
	,
	{GitWriteTree::gitoperationfailed}
	,
	TestID->"trees-index-refs-write-tree-bad-sha"
]


(* ::Subsection:: *)
(*Blobs*)


(* ::Text:: *)
(*GitWriteBlob with a repo which can't be opened (it used to return the data and break the next call)*)


VerificationTest[
	repo = nestedRepo["write-blob-bad-repo"];
	deadRepo = GitInit[FileNameJoin[{$TreesTestRoot, "write-blob-dead-repo"}]];
	GitClose[deadRepo];
	DeleteDirectory[deadRepo["WorkingDirectory"], DeleteContents->True];
	{GitWriteBlob[deadRepo, "text-payload"], GitReadBlob[GitWriteBlob[repo, "next call"]]}
	,
	{$Failed, "next call"}
	,
	{GitWriteBlob::badrepo}
	,
	TestID->"trees-index-refs-write-blob-bad-repo"
]


(* ::Text:: *)
(*Data which isn't a string, e.g., from a failed ExportString (it was written as the symbol name)*)


VerificationTest[
	repo = nestedRepo["write-blob-not-string"];
	{
		GL`GitWriteBlob[repo["GitDirectory"], "ByteString", None, $Failed],
		Quiet[GitWriteBlob[repo, x, "WAV"]],
		GitReadBlob[GitWriteBlob[repo, Range[0, 255], "Byte"], "Byte"] === Range[0, 255]
	}
	,
	{$Failed, $Failed, True}
	,
	{GitWriteBlob::invalidarguments}
	,
	TestID->"trees-index-refs-write-blob-not-string"
]


(* ::Subsection:: *)
(*ToGitObject*)


VerificationTest[
	repo = nestedRepo["togitobject"];
	tree = GitProperties[ToGitObject[repo, "HEAD"], "Tree"];
	blob = ToGitObject[repo, "HEAD:a.txt"];
	{
		ToGitObject[repo, StringTake[GitSHA[tree], 10]] === tree,
		ToGitObject[repo, "HEAD^{tree}"] === tree,
		GitType[blob],
		GitReadBlob[blob],
		ToGitObject[repo, StringTake[GitSHA[blob], 10]] === blob,
		ToGitObject[repo, "HEAD:dir/sub"] === GitExpandTree[tree, 2][[3, "Object"]],
		ToGitObject[repo, "nonexistent"]
	}
	,
	{True, True, "Blob", "a", True, True, $Failed}
	,
	TestID->"trees-index-refs-togitobject"
]


(* ::Subsection:: *)
(*GitMoveBranch*)


(* ::Text:: *)
(*A source which can't be resolved doesn't make the move unconditional.*)


VerificationTest[
	repo = nestedRepo["move-branch-bad-source"];
	first = ToGitObject[repo, "HEAD"];
	writeFile[repo, "a.txt", "changed"];
	GitAdd[repo, "a.txt"];
	second = GitCommit[repo, "second"];
	GitCreateBranch[repo, "b", first];
	{GitMoveBranch["b", second, "deadbeefnotathing"], GitSHA[repo, "b"] === GitSHA[first]}
	,
	{False, True}
	,
	{GitMoveBranch::badcommitish}
	,
	TestID->"trees-index-refs-move-branch-bad-source"
]


VerificationTest[
	repo = nestedRepo["move-branch-sources"];
	first = ToGitObject[repo, "HEAD"];
	writeFile[repo, "a.txt", "changed"];
	GitAdd[repo, "a.txt"];
	second = GitCommit[repo, "second"];
	GitCreateBranch[repo, "b", first];
	{
		GitMoveBranch["b", second, second],
		GitSHA[repo, "b"] === GitSHA[first],
		GitMoveBranch["b", second, first],
		GitSHA[repo, "b"] === GitSHA[second],
		GitMoveBranch["b", first],
		GitSHA[repo, "b"] === GitSHA[first]
	}
	,
	{False, True, True, True, True, True}
	,
	{GitMoveBranch::gitoperationfailed}
	,
	TestID->"trees-index-refs-move-branch-sources"
]


VerificationTest[
	repo = nestedRepo["upstream-branch-missing"];
	messageArguments[GitUpstreamBranch[repo, "nonexistent"]]
	,
	{{"nonexistent"}}
	,
	{GitUpstreamBranch::nolocalbranch}
	,
	TestID->"trees-index-refs-upstream-branch-missing"
]


VerificationTest[
	repo = nestedRepo["move-branch-to-tree"];
	head = ToGitObject[repo, "HEAD"];
	GitCreateBranch[repo, "b"];
	{GitMoveBranch["b", GitProperties[head, "Tree"]], GitSHA[repo, "b"] === GitSHA[head]}
	,
	{False, True}
	,
	{GitMoveBranch::badcommitish}
	,
	TestID->"trees-index-refs-move-branch-to-tree"
]


(* ::Subsection:: *)
(*GitCreateTag*)


(* ::Text:: *)
(*The message gives the reason, not an error left over from an earlier call (here, ToGitObject's).*)


VerificationTest[
	repo = nestedRepo["create-tag-not-commit"];
	tree = GitProperties[ToGitObject[repo, "HEAD"], "Tree"];
	ToGitObject[repo, "stale-error-ref"];
	{messageArguments[GitCreateTag[repo, "lightweight-tree-tag", tree]], GitProperties[repo, "Tags"]}
	,
	{{{"a lightweight tag must point to a commit; give a message to create an annotated tag"}}, {}}
	,
	{GitCreateTag::gitoperationfailed}
	,
	TestID->"trees-index-refs-create-tag-not-commit"
]


VerificationTest[
	repo = nestedRepo["create-tag-missing-target"];
	{
		messageArguments[GitCreateTag[repo, "missing-target-tag", "nonexistent"]],
		messageArguments[GitCreateTag[repo, "missing-target-tag", "nonexistent", "message"]],
		GitProperties[repo, "Tags"]
	}
	,
	{{{"revspec 'nonexistent' not found"}}, {{"revspec 'nonexistent' not found"}}, {}}
	,
	{GitCreateTag::gitoperationfailed, GitCreateTag::gitoperationfailed}
	,
	TestID->"trees-index-refs-create-tag-missing-target"
]


VerificationTest[
	repo = nestedRepo["create-tag"];
	head = ToGitObject[repo, "HEAD"];
	tree = GitProperties[head, "Tree"];
	{
		GitCreateTag[repo, "light"] === head,
		GitCreateTag[repo, "light", tree],
		GitType[GitCreateTag[repo, "annotated", tree, "a tree"]],
		GitProperties[ToGitObject[repo, "annotated"], "TagTarget"] === GitSHA[tree],
		Sort[GitProperties[repo, "Tags"]]
	}
	,
	{True, $Failed, "Tag", True, {"annotated", "light"}}
	,
	{GitCreateTag::gitoperationfailed}
	,
	TestID->"trees-index-refs-create-tag"
]


(* ::Text:: *)
(*An annotated tag with an invalid "Signature" fails with badsignature (it failed with an internal libgit2 message). A lightweight tag has no signature, so it doesn't matter there.*)


VerificationTest[
	repo = nestedRepo["create-tag-bad-signature"];
	head = ToGitObject[repo, "HEAD"];
	{
		GitCreateTag[repo, "no-email", "HEAD", "a tag", "Signature" -> <|"Name" -> "A"|>],
		messageArguments[GitCreateTag[repo, "not-a-signature", "HEAD", "a tag", "Signature" -> "nonsense"]],
		GitProperties[repo, "Tags"],
		GitProperties[GitCreateTag[repo, "good", "HEAD", "a tag", "Signature" -> <|"Name" -> "A", "Email" -> "a@example.com"|>], "TagCommitter"][[{"Name", "Email"}]],
		GitCreateTag[repo, "light", "HEAD", None, "Signature" -> "nonsense"] === head,
		Sort[GitProperties[repo, "Tags"]]
	}
	,
	{$Failed, {{"Signature"}}, {}, <|"Name" -> "A", "Email" -> "a@example.com"|>, True, {"good", "light"}}
	,
	{GitCreateTag::badsignature, GitCreateTag::badsignature}
	,
	TestID->"trees-index-refs-create-tag-bad-signature"
]


GitClose /@ DeleteDuplicates[$treesTestRepos];
Quiet[DeleteDirectory[$TreesTestRoot, DeleteContents->True]];


EndTestSection[]
