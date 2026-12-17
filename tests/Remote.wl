(* ::Package:: *)

BeginTestSection["Remote"]


Needs["GitLink`"];
$TestRepos = FileNameJoin[{If[StringQ[$GitLinkTestDirectory], $GitLinkTestDirectory, NotebookDirectory[]], "repos"}];
$remoteTestDir = FileNameJoin[{$TemporaryDirectory, "remoteTests"}];
Quiet[DeleteDirectory[$remoteTestDir, DeleteContents -> True]];
CreateDirectory[$remoteTestDir];

remoteURI[path_String] := "file://" <> If[$OperatingSystem === "Windows", "/", ""] <> StringReplace[path, "\\" -> "/"];

(* Evaluates expr quietly, and returns {result, messages}, where messages lists the messages GitLink issued as
   {tag, arguments...}. Messages of System` functions (which GitLink may quiet itself) are left out. *)
SetAttributes[remoteMessages, HoldFirst];
remoteMessages[expr_] := Module[{messages = {}, result},
	result = Internal`HandlerBlock[{"Message", AppendTo[messages, #]&}, Quiet[expr]];
	{result, Cases[messages,
		Hold[Message[MessageName[sym_Symbol, tag_String], args___], _] /; Context[sym] =!= "System`" :> {tag, args}]}
];

remoteBranchesOf[repo_] := Sort[GitProperties[repo, "RemoteBranches"]];

appendToConfig[repo_, text_String] := Module[{stream = OpenAppend[FileNameJoin[{repo["GitDirectory"], "config"}]]},
	WriteString[stream, text];
	Close[stream];
];


(* ::Text:: *)
(*A local bare repository, reached through a file:// URL, stands in for a server. It gets the branches master, br2, packed-test and subtrees of the test repo.*)


$remoteSeedDir = FileNameJoin[{$remoteTestDir, "remoteSeed"}];
$remoteBareDir = FileNameJoin[{$remoteTestDir, "remoteBare.git"}];
$remoteWorkDir = FileNameJoin[{$remoteTestDir, "remoteWork"}];
$remoteBranches = {"master", "br2", "packed-test", "subtrees"};


VerificationTest[
	$remoteSeed = GitClone[FileNameJoin[{$TestRepos, "testrepo", ".gitted"}], $remoteSeedDir];
	$remoteBare = GitInit[$remoteBareDir, "Bare" -> True];
	GitAddRemote[$remoteSeed, "remotebare", remoteURI[$remoteBareDir]];
	{
		GitPush[$remoteSeed, "remotebare", "refs/remotes/origin/" <> # <> ":refs/heads/" <> #]& /@ $remoteBranches,
		Sort[GitProperties[$remoteBare, "LocalBranches"]]
	},
	{{True, True, True, True}, Sort[$remoteBranches]},
	TestID -> "remote-setup"
]


(* ::Text:: *)
(*Clone into a directory, and open it*)


VerificationTest[
	$remoteWork = GitClone[remoteURI[$remoteBareDir], $remoteWorkDir];
	{
		MatchQ[$remoteWork, _GitRepo],
		remoteBranchesOf[$remoteWork],
		GitOpen[$remoteWorkDir]["GitDirectory"] === $remoteWork["GitDirectory"],
		GitRepoQ[$remoteWorkDir]
	},
	{True, Sort[Append["origin/" <> #& /@ $remoteBranches, "origin/HEAD"]], True, True},
	TestID -> "remote-clone-open"
]


VerificationTest[
	Table[
		GitClose[GitOpen[$remoteWorkDir]];
		With[{repo = GitOpen[$remoteWorkDir]}, {MatchQ[repo, _GitRepo], GitProperties[repo, "HeadBranch"], GitSHA[repo, "HEAD"]}],
		{3}],
	ConstantArray[{True, "master", GitSHA[$remoteSeed, "origin/master"]}, 3],
	TestID -> "remote-close-open-roundtrip"
]


VerificationTest[
	GitClose[$remoteWork];
	$remoteWork = GitOpen[$remoteWorkDir];
	GitFetch[$remoteWork, "origin"],
	True,
	TestID -> "remote-fetch-after-reopen"
]


(* ::Text:: *)
(*A failed clone leaves nothing behind, and doesn't prevent a clone into the same directory.*)


VerificationTest[
	With[{dir = FileNameJoin[{$remoteTestDir, "remoteFailedClone"}]},
		{
			remoteMessages[GitClone[remoteURI[FileNameJoin[{$remoteTestDir, "remoteNonexistent.git"}]], dir]],
			DirectoryQ[dir],
			GitRepoQ[dir]
		}
	],
	{{$Failed, {{"fetchfailed", _String}}}, False, False},
	SameTest -> MatchQ,
	TestID -> "remote-clone-failed"
]


VerificationTest[
	With[{dir = FileNameJoin[{$remoteTestDir, "remoteFailedClone"}]},
		{GitProperties[GitClone[remoteURI[$remoteBareDir], dir], "HeadBranch"], GitProperties[GitOpen[dir], "HeadBranch"]}
	],
	{"master", "master"},
	TestID -> "remote-clone-after-failed-clone"
]


(* ::Text:: *)
(*Fetch with "Prune": a branch deleted upstream stays as a remote-tracking branch unless pruned.*)


VerificationTest[
	GitDeleteBranch[$remoteBare, "subtrees"];
	{GitFetch[$remoteWork, "origin", "Prune" -> False], MemberQ[remoteBranchesOf[$remoteWork], "origin/subtrees"]},
	{True, True},
	TestID -> "remote-fetch-prune-false"
]


VerificationTest[
	(* "Prune" -> Automatic, and git's remote.origin.prune and fetch.prune aren't set *)
	{GitFetch[$remoteWork, "origin"], MemberQ[remoteBranchesOf[$remoteWork], "origin/subtrees"]},
	{True, True},
	TestID -> "remote-fetch-prune-default"
]


VerificationTest[
	{GitFetch[$remoteWork, "origin", "Prune" -> True], MemberQ[remoteBranchesOf[$remoteWork], "origin/subtrees"],
		MemberQ[remoteBranchesOf[$remoteWork], "origin/br2"]},
	{True, False, True},
	TestID -> "remote-fetch-prune-true"
]


(* ::Text:: *)
(*With "Prune" -> Automatic, follow git's fetch.prune and remote.<name>.prune settings. These call the library function directly, which gets the option value as it is.*)


VerificationTest[
	GitDeleteBranch[$remoteBare, "packed-test"];
	{
		GL`GitFetch[$remoteWork["GitDirectory"], "origin", "", Automatic, Automatic],
		MemberQ[remoteBranchesOf[$remoteWork], "origin/packed-test"]
	},
	{True, True},
	TestID -> "remote-fetch-prune-automatic-unset"
]


VerificationTest[
	appendToConfig[$remoteWork, "[fetch]\n\tprune = true\n"];
	{
		GitFetch[$remoteWork, "origin", "Prune" -> False],
		MemberQ[remoteBranchesOf[$remoteWork], "origin/packed-test"],
		GL`GitFetch[$remoteWork["GitDirectory"], "origin", "", Automatic, Automatic],
		MemberQ[remoteBranchesOf[$remoteWork], "origin/packed-test"]
	},
	{True, True, True, False},
	TestID -> "remote-fetch-prune-automatic-config"
]


(* ::Text:: *)
(*Pushes the remote refuses*)


VerificationTest[
	(* The remote can't create refs/heads/foo/bar, because refs/heads/foo exists. *)
	GitCreateBranch[$remoteBare, "foo", "master"];
	{
		remoteMessages[GitPush[$remoteWork, "origin", "refs/heads/master:refs/heads/foo/bar"]],
		GitBranchQ[$remoteBare, "foo/bar"]
	},
	{{False, {{"refnotpushed", _String?(StringContainsQ["refs/heads/foo/bar"])}}}, False},
	SameTest -> MatchQ,
	TestID -> "remote-push-rejected-by-remote"
]


VerificationTest[
	{
		remoteMessages[GitPush[$remoteWork, "origin", "refs/remotes/origin/br2:refs/heads/master"]],
		GitSHA[$remoteBare, "master"] === GitSHA[$remoteSeed, "origin/master"]
	},
	{{False, {{"uploadfailed", _String}}}, True},
	SameTest -> MatchQ,
	TestID -> "remote-push-non-fast-forward"
]


VerificationTest[
	GitAddRemote[$remoteWork, "remotenowhere", FileNameJoin[{$remoteTestDir, "remoteNonexistent.git"}]];
	{
		remoteMessages[GitPush[$remoteWork, "remotenowhere", "refs/heads/master:refs/heads/master"]],
		remoteMessages[GitFetch[$remoteWork, "remotenowhere"]]
	},
	{{False, {{"noconnect", _String}}}, {False, {{"noconnect", _String}}}},
	SameTest -> MatchQ,
	TestID -> "remote-connect-failed"
]


VerificationTest[
	{GitPush[$remoteWork, "origin", "refs/remotes/origin/br2:refs/heads/remotenewbranch"],
		GitSHA[$remoteBare, "remotenewbranch"] === GitSHA[$remoteWork, "origin/br2"]},
	{True, True},
	TestID -> "remote-push-new-branch"
]


(* ::Text:: *)
(*Checkouts that can't move HEAD (.git/HEAD.lock exists) or write the index (.git/index.lock exists) fail, and say why.*)


VerificationTest[
	GitCreateBranch[$remoteWork, "remotebr2", "origin/br2"];
	With[{lock = FileNameJoin[{$remoteWork["GitDirectory"], "HEAD.lock"}]},
		CreateFile[lock];
		{
			remoteMessages[GitCheckoutReference[$remoteWork, "remotebr2"]],
			GitProperties[$remoteWork, "HeadBranch"],
			Union @@ Values[GitStatus[$remoteWork]],
			DeleteFile[lock]
		}
	],
	{{$Failed, {{"gitoperationfailed", _String}}}, "master", {}, Null},
	SameTest -> MatchQ,
	TestID -> "remote-checkout-head-locked"
]


VerificationTest[
	With[{lock = FileNameJoin[{$remoteWork["GitDirectory"], "HEAD.lock"}]},
		CreateFile[lock];
		{
			remoteMessages[GitCheckoutReference[$remoteWork, "remotebr2", "Force" -> True]],
			GitProperties[$remoteWork, "HeadBranch"],
			DeleteFile[lock]
		}
	],
	{{$Failed, {{"gitoperationfailed", _String}}}, "master", Null},
	SameTest -> MatchQ,
	TestID -> "remote-force-checkout-head-locked"
]


VerificationTest[
	With[{lock = FileNameJoin[{$remoteWork["GitDirectory"], "index.lock"}]},
		CreateFile[lock];
		{
			Last @ remoteMessages[GitCheckoutReference[$remoteWork, "remotebr2", "Force" -> True]],
			DeleteFile[lock]
		}
	],
	{{{"checkoutfailed", _String}}, Null},
	SameTest -> MatchQ,
	TestID -> "remote-force-checkout-index-locked"
]


VerificationTest[
	{
		GitSHA[GitCheckoutReference[$remoteWork, "master", "Force" -> True]] === GitSHA[$remoteWork, "master"],
		GitProperties[$remoteWork, "HeadBranch"],
		Union @@ Values[GitStatus[$remoteWork]]
	},
	{True, "master", {}},
	TestID -> "remote-checkout-after-locks"
]


(* ::Text:: *)
(*A checkout of a commit or branch with the same tree as HEAD, which fails because HEAD can't move, keeps uncommitted changes.*)


VerificationTest[
	GitCreateBranch[$remoteWork, "remotesametree", "HEAD"];
	With[{
		lock = FileNameJoin[{$remoteWork["GitDirectory"], "HEAD.lock"}],
		file = FileNameJoin[{$remoteWorkDir, "README"}]},
		Module[{original = BinaryReadList[file], dirty, result},
			WriteString[file, "uncommitted change\n"];
			Close[file];
			dirty = ReadString[file];
			CreateFile[lock];
			result = {
				remoteMessages[GitCheckoutReference[$remoteWork, GitSHA[$remoteWork, "HEAD"]]],
				remoteMessages[GitCheckoutReference[$remoteWork, "remotesametree"]],
				ReadString[file] === dirty,
				GitProperties[$remoteWork, "HeadBranch"]
			};
			DeleteFile[lock];
			BinaryWrite[file, original];
			Close[file];
			result
		]
	],
	{{$Failed, {{"gitoperationfailed", _String}}}, {$Failed, {{"gitoperationfailed", _String}}}, True, "master"},
	SameTest -> MatchQ,
	TestID -> "remote-checkout-head-locked-keeps-changes"
]


VerificationTest[
	GitDeleteBranch[$remoteWork, "remotesametree"];
	{GitBranchQ[$remoteWork, "remotesametree"], Union @@ Values[GitStatus[$remoteWork]]},
	{False, {}},
	TestID -> "remote-checkout-head-locked-keeps-changes-cleanup"
]


(* ::Text:: *)
(*The test repo has a tag which points to a blob, point_to_blob, and so does a clone of it. libgit2 1.9.8's local transport failed to fetch into such a repo with "object is not a committish"; the build patches it. Here a branch behind origin/master is pulled, which fetches from the test repo itself.*)


VerificationTest[
	Module[{dir = FileNameJoin[{$remoteTestDir, "remoteTagToBlob"}], repo, result},
		repo = GitClone[FileNameJoin[{$TestRepos, "testrepo", ".gitted"}], dir];
		GitCreateBranch[repo, "remotebehind", ToGitObject[repo, "origin/master~2"]];
		GitCheckoutReference[repo, "remotebehind"];
		GitSetUpstreamBranch[repo, "remotebehind", "origin/master"];
		result = {
			GitType[ToGitObject[repo, "point_to_blob"]],
			remoteMessages[GitFetch[repo, "origin"]],
			remoteMessages[GitFetch[repo, "origin", "DownloadTags" -> All]],
			remoteMessages[GitPull[repo] === ToGitObject[repo, "origin/master"]],
			ToGitObject[repo, "remotebehind"] === ToGitObject[repo, "origin/master"],
			GitProperties[repo, "HeadBranch"],
			Union @@ Values[GitStatus[repo]]
		};
		GitClose[repo];
		result
	],
	{"Blob", {True, {}}, {True, {}}, {True, {}}, True, "remotebehind", {}},
	TestID -> "remote-fetch-and-pull-with-tag-to-blob"
]


GitClose /@ {$remoteSeed, $remoteBare, $remoteWork};
Quiet[DeleteDirectory[$remoteTestDir, DeleteContents -> True]];


EndTestSection[]
