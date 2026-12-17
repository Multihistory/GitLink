(* ::Package:: *)

BeginTestSection["Index"]


(* ::Text:: *)
(*The index, as git commands outside GitLink change it, and the files GitInit creates.*)
(*Each test makes its own repos under $IndexTestRoot.*)


Needs["GitLink`"];
$IndexTestRoot = FileNameJoin[{$TemporaryDirectory, "index-tests"}];
Quiet[DeleteDirectory[$IndexTestRoot, DeleteContents->True]];
CreateDirectory[$IndexTestRoot];
$indexTestRepos = {};

newRepo[name_String, opts___] := Module[{repo = GitInit[FileNameJoin[{$IndexTestRoot, name}], opts]},
	AppendTo[$indexTestRepos, repo];
	repo];
repoFile[repo_GitRepo, path__String] := FileNameJoin[{repo["WorkingDirectory"], path}];
gitFile[repo_GitRepo, name_String] := FileNameJoin[{repo["GitDirectory"], name}];
writeFile[repo_GitRepo, path__String, contents_String] := Export[repoFile[repo, path], contents, "Text"];
readFile[repo_GitRepo, path__String] := Import[repoFile[repo, path], "Text"];
(* the contents of the files in the tree of a commit *)
files[commit_GitObject] := Association[#["Name"] -> GitReadBlob[#["Object"]]& /@ GitExpandTree[commit]];
(* Replaces the index file, as a git command would, behind GitLink's back (and forgets the repo properties that GitLink
   keeps for a second) *)
restoreIndex[repo_GitRepo, saved_String] := (
	DeleteFile[gitFile[repo, "index"]];
	CopyFile[saved, gitFile[repo, "index"]];
	GitLink`Private`FlushRepoPropertiesCache[]);
(* a repo with one commit containing a.txt and b.txt *)
twoFileRepo[name_String] := Module[{repo = newRepo[name]},
	writeFile[repo, "a.txt", "a0"];
	writeFile[repo, "b.txt", "b0"];
	GitAdd[repo, All];
	GitCommit[repo, "c1"];
	repo];


(* ::Subsection:: *)
(*An index changed on disk*)


(* ::Text:: *)
(*libgit2 keeps the index of a repo in memory. GitCommit committed that copy, even if a git command had changed the index file since (e.g., git add, or git commit, whose commit was then undone).*)


VerificationTest[
	repo = twoFileRepo["commit-index-changed-on-disk"];
	saved = CopyFile[gitFile[repo, "index"], FileNameJoin[{$IndexTestRoot, "commit-index-changed-on-disk.index"}]];
	writeFile[repo, "a.txt", "a1"];
	GitAdd[repo, "a.txt"];
	restoreIndex[repo, saved];
	c2 = GitCommit[repo, "c2"];
	{files[c2], Values[GitStatus[repo][[{"Modified", "IndexModified"}]]]}
	,
	{<|"a.txt" -> "a0", "b.txt" -> "b0"|>, {{"a.txt"}, {}}}
	,
	TestID->"index-commit-index-changed-on-disk"
]


(* ::Text:: *)
(*The same for a file that was staged on disk only (GitAdd of a.txt, while the index in memory is the one before it).*)


VerificationTest[
	repo = twoFileRepo["commit-staged-on-disk"];
	saved = CopyFile[gitFile[repo, "index"], FileNameJoin[{$IndexTestRoot, "commit-staged-on-disk.index"}]];
	writeFile[repo, "a.txt", "a1"];
	GitAdd[repo, "a.txt"];
	staged = CopyFile[gitFile[repo, "index"], FileNameJoin[{$IndexTestRoot, "commit-staged-on-disk-staged.index"}]];
	restoreIndex[repo, saved];
	(* GitStatus reads the index file, which loads the old index into memory *)
	status = Values[GitStatus[repo][[{"Modified", "IndexModified"}]]];
	restoreIndex[repo, staged];
	c2 = GitCommit[repo, "c2"];
	{status, files[c2], Flatten[Values[GitStatus[repo]]]}
	,
	{{{"a.txt"}, {}}, <|"a.txt" -> "a1", "b.txt" -> "b0"|>, {}}
	,
	TestID->"index-commit-staged-on-disk"
]


(* ::Text:: *)
(*GitProperties lists the conflicts of the index on disk.*)


VerificationTest[
	repo = newRepo["conflicts-changed-on-disk"];
	writeFile[repo, "c.txt", "base"];
	GitAdd[repo, "c.txt"];
	base = GitCommit[repo, "base"];
	GitCreateBranch[repo, "theirs"];
	writeFile[repo, "c.txt", "ours"];
	GitAdd[repo, "c.txt"];
	GitCommit[repo, "ours"];
	theirs = GitCommit[repo, "theirs", GitWriteTree[{<|"Object" -> GitWriteBlob[repo, "theirs"], "Name" -> "c.txt", "FileMode" -> "Blob"|>}], {base}];
	GitCherryPick[repo, theirs, "master"];
	conflicted = CopyFile[gitFile[repo, "index"], FileNameJoin[{$IndexTestRoot, "conflicts-changed-on-disk.index"}]];
	writeFile[repo, "c.txt", "resolved"];
	GitAdd[repo, "c.txt"];
	resolved = GitProperties[repo, "Conflicts"];
	restoreIndex[repo, conflicted];
	{resolved, GitProperties[repo, "Conflicts"]}
	,
	{{}, {<|"AncestorFileName" -> "c.txt", "OurFileName" -> "c.txt", "TheirFileName" -> "c.txt"|>}}
	,
	TestID->"index-conflicts-changed-on-disk"
]


(* ::Text:: *)
(*GitAdd and GitReset change the index on disk, not the one in memory.*)


VerificationTest[
	repo = twoFileRepo["add-reset-index-changed-on-disk"];
	saved = CopyFile[gitFile[repo, "index"], FileNameJoin[{$IndexTestRoot, "add-reset-index-changed-on-disk.index"}]];
	writeFile[repo, "a.txt", "a1"];
	writeFile[repo, "b.txt", "b1"];
	GitAdd[repo, "a.txt"];
	restoreIndex[repo, saved];
	{
		GitAdd[repo, "b.txt"],
		Values[GitStatus[repo][[{"Modified", "IndexModified"}]]],
		GitReset[repo, "b.txt"],
		Values[GitStatus[repo][[{"Modified", "IndexModified"}]]]
	}
	,
	{{"b.txt"}, {{"a.txt"}, {"b.txt"}}, {"b.txt"}, {{"a.txt", "b.txt"}, {}}}
	,
	TestID->"index-add-reset-index-changed-on-disk"
]


(* ::Subsection:: *)
(*Files in the git directory*)


(* ::Text:: *)
(*GitInit creates the git directory with the permissions of the umask, as git init does, not as a repo shared with the group (core.sharedRepository = group), whose directories were group-writable, so that other users of the group could add hooks or replace the configuration.*)


(* whether the group and others can write to a directory, and whether it has the setgid bit, from the permissions which
   ls shows, e.g., drwxr-xr-x *)
sharing[path_String] := StringTake[StringTake[RunProcess[{"ls", "-ld", path}, "StandardOutput"], 10], {{6}, {7}, {9}}];

VerificationTest[
	repo = newRepo["init-permissions"];
	bareRepo = newRepo["init-permissions-bare", "Bare" -> True];
	reference = CreateDirectory[FileNameJoin[{$IndexTestRoot, "init-permissions-reference"}]];
	{
		StringContainsQ[Import[gitFile[#, "config"], "Text"], "sharedrepository", IgnoreCase -> True]& /@ {repo, bareRepo},
		If[$OperatingSystem === "Windows",
			True,
			sharing /@ {repo["GitDirectory"], gitFile[repo, "hooks"], bareRepo["GitDirectory"]} === ConstantArray[sharing[reference], 3]]
	}
	,
	{{False, False}, True}
	,
	TestID->"index-init-permissions"
]


(* ::Text:: *)
(*As before, git refuses a forced push to a GitInit repo, e.g., a bare one used as a remote: receive.denyNonFastforwards is set (libgit2 sets it only in a shared repo).*)


VerificationTest[
	repo = newRepo["init-deny-non-fast-forwards"];
	bareRepo = newRepo["init-deny-non-fast-forwards-bare", "Bare" -> True];
	StringContainsQ[Import[gitFile[#, "config"], "Text"], RegularExpression["(?i)denynonfastforwards\\s*=\\s*true"]]& /@ {repo, bareRepo}
	,
	{True, True}
	,
	TestID->"index-init-deny-non-fast-forwards"
]


GitClose /@ DeleteDuplicates[$indexTestRepos];
Quiet[DeleteDirectory[$IndexTestRoot, DeleteContents->True]];


EndTestSection[]
