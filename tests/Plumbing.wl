(* ::Package:: *)

BeginTestSection["Plumbing"]


Needs["GitLink`"];
$TestRepos = FileNameJoin[{If[StringQ[$GitLinkTestDirectory], $GitLinkTestDirectory, NotebookDirectory[]], "repos"}];
$PlumbingDirectory = FileNameJoin[{$TemporaryDirectory, "plumbingTests"}];
Quiet[DeleteDirectory[$PlumbingDirectory, DeleteContents -> True]];
CreateDirectory[$PlumbingDirectory];

$PlumbingHead = "099fabac3a9ea935598528c27f866e34089c2eff"; (* HEAD of tests/repos/testrepo *)
$PlumbingTree = "45dd856fdd4d89b884c340ba0e047752d9b085d6"; (* its tree *)

(* The arguments of the messages issued while evaluating expr. Unlike a Block of $Messages, this leaves the messages
   for VerificationTest to see, which it doesn't on 12.x. *)
SetAttributes[plumbingMessageArguments, HoldFirst];
plumbingMessageArguments[expr_] := Module[{args = {}},
	Internal`HandlerBlock[{"Message", Function[msg, If[Last[msg],
		args = Join[args, Cases[msg, HoldPattern[Message[_, a___]] :> {a}, {1}]]]]},
		expr];
	args];

(* A new copy of tests/repos/testrepo (with nothing checked out), so that each test has a repo of its own *)
plumbingRepoCopy[name_String] := With[{dir = FileNameJoin[{$PlumbingDirectory, name}]},
	CreateDirectory[dir];
	CopyDirectory[FileNameJoin[{$TestRepos, "testrepo", ".gitted"}], FileNameJoin[{dir, ".git"}]];
	dir
]

(* Writes a loose object to a repo and returns its SHA. This makes objects that GitLink can't create, such as commits
   with non-UTF-8 text or extreme dates. Loose objects are zlib streams; this one uses uncompressed blocks. *)
plumbingAdler32[bytes_List] := Module[{a = 1, b = 0},
	Scan[(a = Mod[a + #, 65521]; b = Mod[b + a, 65521]) &, bytes];
	65536 b + a
]
plumbingZlib[bytes_List] := Module[{blocks = If[bytes === {}, {{}}, Partition[bytes, UpTo[65535]]]},
	Join[{120, 1},
		Flatten[MapIndexed[
			Join[{Boole[#2 === {Length[blocks]}]}, Reverse[IntegerDigits[Length[#1], 256, 2]],
				Reverse[IntegerDigits[65535 - Length[#1], 256, 2]], #1] &,
			blocks]],
		IntegerDigits[plumbingAdler32[bytes], 256, 4]]
]
plumbingWriteObject[dir_String, type_String, content_List] := Module[{raw, sha, file, stream},
	raw = Join[ToCharacterCode[type <> " " <> ToString[Length[content]]], {0}, content];
	sha = Hash[ByteArray[raw], "SHA1", "HexString"];
	file = FileNameJoin[{dir, ".git", "objects", StringTake[sha, 2], StringDrop[sha, 2]}];
	Quiet[CreateDirectory[DirectoryName[file]]];
	stream = OpenWrite[file, BinaryFormat -> True];
	BinaryWrite[stream, plumbingZlib[raw]];
	Close[stream];
	sha
]
(* A commit of testrepo's tree, given the rest of the commit as bytes *)
plumbingWriteCommit[dir_String, rest_List] :=
	plumbingWriteObject[dir, "commit", Join[ToCharacterCode["tree " <> $PlumbingTree <> "\n"], rest]]


(* ::Text:: *)
(*A package that loads GitLink privately leaves GitLink` off $ContextPath (as SetReplace did). The library must still*)
(*return GitLink` symbols, accept them as arguments, and issue messages for GitLink` symbols, without creating symbols*)
(*in the caller's context.*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingContextRepo"], globalNames = Names["Global`*"], checks},
		checks = Block[{$ContextPath = {"System`"}, $Context = "PlumbingContextTest`"},
			Module[{repo, commit, tree, expanded, result},
				repo = GitOpen[dir];
				commit = ToGitObject[repo, "HEAD"];
				tree = GitProperties[commit]["Tree"];
				expanded = GitExpandTree[tree];
				result = <|
					"GitOpen" -> MatchQ[repo, GitRepo[_Association]],
					"GitSHA" -> GitSHA[repo, "HEAD"] === $PlumbingHead,
					"ToGitObject" -> MatchQ[commit, GitObject[$PlumbingHead, repo]],
					"Tree" -> MatchQ[tree, GitObject[$PlumbingTree, repo]],
					"GitExpandTree" -> MatchQ[expanded, {__Association}] && MatchQ[Lookup[expanded, "Object"], {__GitObject}],
					"GitRange" -> MatchQ[GitRange[repo, commit], {__GitObject}],
					"GitMergeBase" -> GitMergeBase[repo, commit, commit] === commit,
					"GitAddRemote" -> GitAddRemote[repo, "bad name!", "x"] === $Failed
				|>;
				GitClose[repo];
				result
			]
		];
		Join[checks, <|
			"NoContextSymbols" -> Names["PlumbingContextTest`*"] === {},
			"NoGlobalSymbols" -> Select[Complement[Names["Global`*"], globalNames], StringFreeQ[#, "$"] &] === {}
		|>]
	],
	<|"GitOpen" -> True, "GitSHA" -> True, "ToGitObject" -> True, "Tree" -> True, "GitExpandTree" -> True,
		"GitRange" -> True, "GitMergeBase" -> True, "GitAddRemote" -> True, "NoContextSymbols" -> True,
		"NoGlobalSymbols" -> True|>,
	{GitAddRemote::badremotename},
	TestID -> "Plumbing-ContextPath"
]


(* ::Text:: *)
(*Messages of library functions which aren't GitLink` symbols mustn't create symbols either*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingSetHeadRepo"], names = Names["*`GitSetHead"], result},
		result = Quiet[GL`GitSetHead[FileNameJoin[{dir, ".git"}], "plumbingNoSuchReference"]];
		GitClose[GitOpen[dir]];
		{result, Complement[Names["*`GitSetHead"], names]}
	],
	{$Failed, {}},
	TestID -> "Plumbing-InternalMessageSymbol"
]


(* ::Text:: *)
(*Time stamps are in the signature's own time zone, whatever the machine's is*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingTimeStampRepo"], tz = Environment["TZ"], stamp},
		SetEnvironment["TZ" -> "Asia/Tokyo"];
		stamp = GitProperties[ToGitObject[GitOpen[dir], "HEAD"]]["Author"]["TimeStamp"];
		SetEnvironment["TZ" -> If[StringQ[tz], tz, None]];
		GitClose[GitOpen[dir]];
		{UnixTime[stamp], stamp["TimeZone"] == -7, DateList[stamp, TimeZone -> stamp["TimeZone"]] == {2012, 7, 16, 15, 23, 16}}
	],
	{1342477396, True, True},
	TestID -> "Plumbing-TimeStamp"
]


(* ::Text:: *)
(*Times before 1970 and beyond what the C library can represent (this one crashed the kernel)*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingExtremeTimeRepo"], sha, props},
		sha = plumbingWriteCommit[dir, ToCharacterCode[
			"author A <a@example.com> 99999999999999999 +0900\ncommitter C <c@example.com> -100000 -0130\n\nextreme times\n"]];
		props = GitProperties[ToGitObject[GitOpen[dir], sha]];
		GitClose[GitOpen[dir]];
		{
			DateObjectQ[props["Author"]["TimeStamp"]] && props["Author"]["TimeStamp"]["Year"] == 3168875820,
			UnixTime[props["Committer"]["TimeStamp"]],
			props["Committer"]["TimeStamp"]["TimeZone"] == -1.5
		}
	],
	{True, -100000, True},
	TestID -> "Plumbing-ExtremeTimeStamps"
]


(* ::Text:: *)
(*git text needn't be UTF-8: a Latin-1 commit lost the whole result*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingLatin1Repo"], sha, props},
		(* ToCharacterCode gives single bytes for these characters, i.e. Latin-1 *)
		sha = plumbingWriteCommit[dir, ToCharacterCode[
			"author Ren\[EAcute] <a@example.com> 1342477396 +0200\ncommitter A <a@example.com> 1342477396 +0200\nencoding ISO-8859-1\n\ncaf\[EAcute] message\n"]];
		props = GitProperties[ToGitObject[GitOpen[dir], sha]];
		GitClose[GitOpen[dir]];
		{AssociationQ[props] && StringContainsQ[props["Message"], "caf\[EAcute] message"], props["Author"]["Name"]}
	],
	{True, "Ren\[EAcute]"},
	TestID -> "Plumbing-NonUTF8Text"
]


(* ::Text:: *)
(*Non-ASCII names and backslashes in association keys and message parameters*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingRemoteNamesRepo"], repo, remotes, args},
		repo = GitOpen[dir];
		remotes = GitAddRemote[repo, "plumbing\[IAcute]gin\:4e2d", FileNameJoin[{$PlumbingDirectory, "plumbingNoRemote"}]];
		args = plumbingMessageArguments[GitAddRemote[repo, "bad\\name", "x"]];
		GitClose[repo];
		{MemberQ[Keys[remotes], "plumbing\[IAcute]gin\:4e2d"], MemberQ[Flatten[args], "bad\\name"]}
	],
	{True, True},
	{GitAddRemote::badremotename},
	TestID -> "Plumbing-UnicodeAndBackslashes"
]


(* ::Text:: *)
(*A failure to create a remote gives libgit2's reason, rather than leaving the message's `1` unfilled*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingDuplicateRemoteRepo"], repo, result, args},
		repo = GitOpen[dir];
		args = plumbingMessageArguments[result = GitAddRemote[repo, "test", "x"]]; (* testrepo has a remote "test" *)
		GitClose[repo];
		{result, MatchQ[args, {{s_String}} /; StringContainsQ[s, "already exists"]]}
	],
	{$Failed, True},
	{GitAddRemote::gitoperationfailed},
	TestID -> "Plumbing-DuplicateRemote"
]


(* ::Text:: *)
(*The repository state of a cherry-pick or revert of several commits*)


VerificationTest[
	Table[
		Module[{dir = plumbingRepoCopy["plumbingState" <> file], state},
			CreateDirectory[FileNameJoin[{dir, ".git", "sequencer"}]];
			Export[FileNameJoin[{dir, ".git", "sequencer", "todo"}], "pick " <> $PlumbingHead <> " x\n", "Text"];
			Export[FileNameJoin[{dir, ".git", file}], $PlumbingHead <> "\n", "Text"];
			state = GitProperties[GitOpen[dir], "State"];
			GitClose[GitOpen[dir]];
			state
		],
		{file, {"CHERRY_PICK_HEAD", "REVERT_HEAD"}}
	],
	{"CherryPick", "Revert"},
	TestID -> "Plumbing-SequenceState"
]


(* ::Text:: *)
(*A failed GitOpen returns $Failed, and later calls still work*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingOpenRepo"], results},
		results = {GL`GitOpen[FileNameJoin[{$PlumbingDirectory, "plumbingNoRepo"}]], GL`GitOpen[dir]};
		GitClose[GitOpen[dir]];
		{First[results], Head[Last[results]]}
	],
	{$Failed, GitRepo},
	{GitOpen::badrepo},
	TestID -> "Plumbing-FailedOpen"
]


(* ::Text:: *)
(*An argument that isn't a string where one is expected is skipped, rather than breaking this and later calls*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingNonStringRepo"], results},
		results = {
			GL`GitBranchQ[FileNameJoin[{dir, ".git"}], File["master"]],
			GL`GitBranchQ[FileNameJoin[{dir, ".git"}], "master"]
		};
		GitClose[GitOpen[dir]];
		results
	],
	{False, True},
	TestID -> "Plumbing-NonStringArgument"
]


(* ::Text:: *)
(*A path, branch or command that isn't a string gives a message, rather than crashing the kernel (GitAdd and GitReset passed an unevaluated expression for a path that ExpandFileName couldn't expand)*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingNonStringPathRepo"], gitDirectory, results},
		gitDirectory = FileNameJoin[{dir, ".git"}];
		results = {
			GL`GitAddRemovePath[gitDirectory, File["README"], "GitAdd", False],
			GL`GitAddRemovePath[gitDirectory, File["README"], "GitReset", False],
			GL`GitAddRemovePath[gitDirectory, "README", File["GitAdd"], False],
			GL`GitMoveBranch[gitDirectory, File["master"], $PlumbingHead, None],
			GL`GitCherryPickCommit[gitDirectory, $PlumbingHead, $PlumbingHead, File["master"]],
			GL`GitBranchQ[gitDirectory, "master"]
		};
		GitClose[GitOpen[dir]];
		results
	],
	{{}, {}, {}, False, $Failed, True},
	{GitAdd::invalidarguments, GitReset::invalidarguments, General::invalidarguments,
		GitMoveBranch::invalidarguments, GitCherryPick::invalidarguments},
	TestID -> "Plumbing-NonStringPath"
]


(* ::Text:: *)
(*A signature without an email address (this crashed the kernel)*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingSignatureRepo"], repo, commit, result},
		repo = GitOpen[dir];
		commit = ToGitObject[repo, "HEAD"];
		result = Quiet[GitCommit[repo, "plumbing", GitProperties[commit]["Tree"], {commit},
			"AuthorSignature" -> <|"Name" -> "plumbing"|>]];
		GitClose[repo];
		MatchQ[result, _GitObject | $Failed]
	],
	True,
	TestID -> "Plumbing-SignatureWithoutEmail"
]


(* ::Text:: *)
(*The library's version number sorts like the version*)


VerificationTest[
	With[{info = $GitLibraryInformation},
		With[{version = FromDigits /@ StringSplit[info["VersionString"], "."]},
			{info["VersionNumber"] == version[[1]] + version[[2]] / 100, info["ReleaseNumber"] == version[[3]],
				AllTrue[Lookup[info, {"SystemConfigSearchPath", "GlobalConfigSearchPath", "XdgConfigSearchPath", "DefaultTemplatePath"}], StringQ]}
		]
	],
	{True, True, True},
	TestID -> "Plumbing-VersionNumber"
]


(* ::Text:: *)
(*A commit's signature, given back as the signature of a new commit, keeps its time and time zone exactly, even when the machine's time zone (here Asia/Tokyo, +9) is not the signature's (-7). The TZ environment variable is restored afterwards.*)


VerificationTest[
	Module[{dir = plumbingRepoCopy["plumbingSignatureRoundTripRepo"], tz = Environment["TZ"], repo, commit, author, result},
		SetEnvironment["TZ" -> "Asia/Tokyo"];
		repo = GitOpen[dir];
		commit = ToGitObject[repo, "HEAD"];
		author = GitProperties[commit]["Author"];
		result = GitCommit[repo, "plumbing", GitProperties[commit]["Tree"], {commit}, "AuthorSignature" -> author];
		SetEnvironment["TZ" -> If[StringQ[tz], tz, None]];
		GitClose[repo];
		{UnixTime[result["Author"]["TimeStamp"]], result["Author"] === author, Environment["TZ"] === tz}
	],
	{1342477396, True, True},
	TestID -> "Plumbing-SignatureRoundTrip"
]


Quiet[DeleteDirectory[$PlumbingDirectory, DeleteContents -> True]];


EndTestSection[]
