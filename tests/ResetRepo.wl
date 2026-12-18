(* ::Package:: *)

BeginTestSection["ResetRepo"]


(* ::Text:: *)
(*GitResetRepo, which does what git reset --soft, --mixed or --hard does with a commit (and no paths).*)
(*Each test makes its own repo under $rrTestRoot. The tests at the end compare GitResetRepo with git reset, where git is installed.*)
(*The test files share the Global` context, so the names of the helpers here start with rr.*)


Needs["GitLink`"];
$rrTestRoot = FileNameJoin[{$TemporaryDirectory, "reset-repo-tests"}];
Quiet[DeleteDirectory[$rrTestRoot, DeleteContents->True]];
Quiet[CreateDirectory[$rrTestRoot]];
$rrCount = 0;

(* Evaluates code with $Repo set to a new repo in $RepoDirectory, and deletes the repo afterwards. *)
SetAttributes[rrWithRepo, HoldFirst];
rrWithRepo[code_, opts___] :=
	Block[{$RepoDirectory, $Repo, result},
		$RepoDirectory = FileNameJoin[{$rrTestRoot, "repo-" <> ToString[++$rrCount]}];
		$Repo = GitInit[$RepoDirectory, opts];
		result = CheckAbort[code, $Aborted];
		GitClose[$Repo];
		Quiet[DeleteDirectory[$RepoDirectory, DeleteContents->True]];
		result
	];

rrFile[path__String] := FileNameJoin[{$RepoDirectory, path}];
rrGitFile[path__String] := FileNameJoin[{$Repo["GitDirectory"], path}];
(* Changes a file of the working tree, and with rrWriteFile, adds it to the index *)
rrPutFile[path__String, content_String] := Export[rrFile[path], content, "Text"];
rrWriteFile[path__String, content_String] := (rrPutFile[path, content]; GitAdd[$Repo, rrFile[path]]);
rrReadFile[path__String] := If[FileExistsQ[rrFile[path]], ReadString[rrFile[path]], None];
(* Writes a file in the git directory, as a git command would, and forgets the repo properties that GitLink keeps for a
   second *)
rrPutGitFile[path__String, content_String] := (Export[rrGitFile[path], content, "Text"]; GitLink`Private`FlushRepoPropertiesCache[]);

(* Commits that don't touch HEAD, the index or the working tree *)
rrTree[files_Association] :=
	GitWriteTree[KeyValueMap[<|"Object" -> GitWriteBlob[$Repo, #2], "Name" -> #1, "FileMode" -> "Blob"|>&, files]];
rrCommit[files_Association, parents_List] := GitCommit[$Repo, "commit", rrTree[files], GitSHA /@ parents];

rrStatus[] := DeleteCases[GitStatus[$Repo], {}];
rrState[] := GitProperties[$Repo, "State"];
rrGitFilesExist[names_List] := FileExistsQ[rrGitFile[#]]& /@ names;

(* The messages that evaluating expr gives, as {tag, text}, with the text as it is shown: that of the function's own
   message, or else of General's *)
SetAttributes[rrMessageTexts, HoldFirst];
rrMessageTexts[expr_] :=
	Module[{messages = {}},
		Internal`HandlerBlock[{"Message", AppendTo[messages, #]&}, expr];
		Cases[messages, Hold[Message[MessageName[symbol_Symbol, tag_String], args___], True] :>
			{tag, ToString[StringForm[Replace[MessageName[symbol, tag], _MessageName :> MessageName[General, tag]], args]]}]
	];

(* Sets the skip-worktree bit of the index entries of the files, as git update-index --skip-worktree (or a sparse
   checkout) does: rewrites the index, of version 2 as libgit2 writes it, as version 3, whose entries can have that bit.
   The checksum at its end is left as zeros, as git writes it with index.skipHash, and libgit2 reads it. *)
rrSetSkipWorktree[paths_List] :=
	Module[{bytes = BinaryReadList[rrGitFile["index"]], position = 13, entries = {}, flags, length, stream},
		If[bytes[[1 ;; 8]] =!= Join[ToCharacterCode["DIRC"], {0, 0, 0, 2}], Return[$Failed]];
		Do[
			flags = FromDigits[bytes[[position + 60 ;; position + 61]], 256];
			length = BitAnd[flags, 16^^FFF];
			AppendTo[entries,
				If[MemberQ[paths, FromCharacterCode[bytes[[position + 62 ;; position + 61 + length]], "UTF-8"]],
					(* the extended flag, then the extended flags with skip-worktree, the path, and 1 to 8 NULs *)
					Join[bytes[[position ;; position + 59]], IntegerDigits[BitOr[flags, 16^^4000], 256, 2], {16^^40, 0},
						bytes[[position + 62 ;; position + 61 + length]], ConstantArray[0, 8 - Mod[64 + length, 8]]],
					bytes[[position ;; position + BitAnd[62 + length + 8, -8] - 1]]]];
			position += BitAnd[62 + length + 8, -8],
			{FromDigits[bytes[[9 ;; 12]], 256]}];
		stream = OpenWrite[rrGitFile["index"], BinaryFormat -> True];
		BinaryWrite[stream, Join[ToCharacterCode["DIRC"], {0, 0, 0, 3}, bytes[[9 ;; 12]], Flatten[entries],
			bytes[[position ;; -21]], ConstantArray[0, 20]]];
		Close[stream];
	];

(* Sets the assume-unchanged bit of the index entries of the files, as git update-index --assume-unchanged does: the high
   bit of their flags, in an index of version 2, as libgit2 writes it. The checksum is left as zeros, as above. *)
rrSetAssumeUnchanged[paths_List] :=
	Module[{bytes = BinaryReadList[rrGitFile["index"]], position = 13, flags, length, stream},
		If[bytes[[1 ;; 8]] =!= Join[ToCharacterCode["DIRC"], {0, 0, 0, 2}], Return[$Failed]];
		Do[
			flags = FromDigits[bytes[[position + 60 ;; position + 61]], 256];
			length = BitAnd[flags, 16^^FFF];
			If[MemberQ[paths, FromCharacterCode[bytes[[position + 62 ;; position + 61 + length]], "UTF-8"]],
				bytes[[position + 60 ;; position + 61]] = IntegerDigits[BitOr[flags, 16^^8000], 256, 2]];
			position += BitAnd[62 + length + 8, -8],
			{FromDigits[bytes[[9 ;; 12]], 256]}];
		bytes[[-20 ;;]] = ConstantArray[0, 20];
		stream = OpenWrite[rrGitFile["index"], BinaryFormat -> True];
		BinaryWrite[stream, bytes];
		Close[stream];
	];

(* The paths of the index entries that have the assume-unchanged bit, in an index of version 2 or 3 *)
rrAssumeUnchanged[] :=
	Module[{bytes = BinaryReadList[rrGitFile["index"]], position = 13, flags, length, start, paths = {}},
		Do[
			flags = FromDigits[bytes[[position + 60 ;; position + 61]], 256];
			length = BitAnd[flags, 16^^FFF];
			(* entries with extended flags have two more bytes of flags *)
			start = If[BitAnd[flags, 16^^4000] != 0, 64, 62];
			If[BitAnd[flags, 16^^8000] != 0,
				AppendTo[paths, FromCharacterCode[bytes[[position + start ;; position + start + length - 1]], "UTF-8"]]];
			position += BitAnd[start + length + 8, -8],
			{FromDigits[bytes[[9 ;; 12]], 256]}];
		paths
	];

(* The entries of the reflog of a ref in a git directory, as {old SHA, new SHA, message} *)
rrReflogOf[gitDirectory_String, ref_String] :=
	With[{file = FileNameJoin[Join[{gitDirectory, "logs"}, StringSplit[ref, "/"]]]},
		If[FileExistsQ[file],
			{StringTake[#, 40], StringTake[#, {42, 81}], StringDrop[#, StringPosition[#, "\t", 1][[1, 1]]]}& /@
				ReadList[file, String],
			{}]];
rrReflog[ref_String] := rrReflogOf[$Repo["GitDirectory"], ref];

(* c1, and c2 after it on master, with a staged change to a.txt and an unstaged one to b.txt *)
rrTwoCommits[] :=
	Module[{c1, c2},
		rrWriteFile["a.txt", "a1"]; rrWriteFile["b.txt", "b1"];
		c1 = GitCommit[$Repo, "c1"];
		rrWriteFile["a.txt", "a2"]; rrWriteFile["b.txt", "b2"]; rrWriteFile["c.txt", "c2"];
		c2 = GitCommit[$Repo, "c2"];
		rrWriteFile["a.txt", "a-staged"];
		rrPutFile["b.txt", "b-unstaged"];
		{c1, c2}
	];

(* A cherry-pick that stopped on a conflict in c.txt, with d.txt picked: GitCherryPick[repo, commit, branch] leaves it in
   the index and the working tree, with CHERRY_PICK_HEAD and MERGE_MSG, as git cherry-pick does. Returns the HEAD commit. *)
rrConflictedCherryPick[] :=
	Module[{base, ours, theirs},
		rrWriteFile["c.txt", "base"]; rrWriteFile["d.txt", "d0"];
		base = GitCommit[$Repo, "base"];
		rrWriteFile["c.txt", "ours"];
		ours = GitCommit[$Repo, "ours"];
		theirs = rrCommit[<|"c.txt" -> "theirs", "d.txt" -> "d1"|>, {base}];
		GitCherryPick[$Repo, theirs, "master"];
		GitLink`Private`FlushRepoPropertiesCache[];
		ours
	];


(* ::Subsection:: *)
(*Modes*)


(* "Soft" moves the branch, "Mixed" also resets the index, and "Hard" also the working tree. Each returns the commit. *)
VerificationTest[
	Table[
		rrWithRepo[
			Module[{c1, c2, result},
				{c1, c2} = rrTwoCommits[];
				result = GitResetRepo[$Repo, c1, mode];
				{result === c1, ToGitObject[$Repo, "master"] === c1, GitProperties[$Repo, "HeadBranch"],
					rrReadFile /@ {"a.txt", "b.txt", "c.txt"}, rrStatus[]}
			]],
		{mode, {"Soft", "Mixed", "Hard"}}]
	,
	{
		{True, True, "master", {"a-staged", "b-unstaged", "c2"},
			<|"Modified" -> {"b.txt"}, "IndexNew" -> {"c.txt"}, "IndexModified" -> {"a.txt", "b.txt"}|>},
		{True, True, "master", {"a-staged", "b-unstaged", "c2"}, <|"New" -> {"c.txt"}, "Modified" -> {"a.txt", "b.txt"}|>},
		{True, True, "master", {"a1", "b1", None}, <||>}
	}
	,
	TestID -> "reset-repo-Modes"
]


(* The mode is "Mixed" by default, and its name is in any case. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			{c1, c2} = rrTwoCommits[];
			{
				GitResetRepo[$Repo, c1] === c1,
				rrReadFile["a.txt"],
				rrStatus[],
				GitResetRepo[$Repo, c2, "SOFT"] === c2,
				rrStatus[],
				GitResetRepo[$Repo, c2, "mixed"] === c2,
				rrStatus[],
				GitResetRepo[$Repo, c1, "hArD"] === c1,
				rrReadFile /@ {"a.txt", "b.txt", "c.txt"},
				rrStatus[]
			}
		]]
	,
	{
		True, "a-staged", <|"New" -> {"c.txt"}, "Modified" -> {"a.txt", "b.txt"}|>,
		True, <|"New" -> {"c.txt"}, "Modified" -> {"a.txt", "b.txt"}, "IndexModified" -> {"a.txt", "b.txt"}, "IndexDeleted" -> {"c.txt"}|>,
		True, <|"Modified" -> {"a.txt", "b.txt"}|>,
		True, {"a1", "b1", None}, <||>
	}
	,
	TestID -> "reset-repo-ModeNames"
]


(* The commit is a GitObject, or anything git takes for a commit: a branch, a tag (whose commit is returned), a SHA, or an
   expression like HEAD~1. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2, c3, results},
			rrWriteFile["a.txt", "a1"]; c1 = GitCommit[$Repo, "c1"];
			rrWriteFile["a.txt", "a2"]; c2 = GitCommit[$Repo, "c2"];
			rrWriteFile["a.txt", "a3"]; c3 = GitCommit[$Repo, "c3"];
			GitCreateBranch[$Repo, "other", c1];
			GitCreateTag[$Repo, "light", c2];
			GitCreateTag[$Repo, "annotated", c1, "An annotated tag"];
			results = {
				GitResetRepo[$Repo, "HEAD~1", "Hard"] === c2,
				GitResetRepo[$Repo, "other", "Hard"] === c1,
				GitResetRepo[$Repo, GitSHA[c3], "Hard"] === c3,
				GitResetRepo[$Repo, "light", "Hard"] === c2,
				GitResetRepo[$Repo, "annotated", "Hard"] === c1,
				GitResetRepo[$Repo, StringTake[GitSHA[c3], 7], "Hard"] === c3,
				GitResetRepo[$Repo, ToGitObject[$Repo, "annotated"], "Hard"] === c1,
				GitResetRepo[$Repo, "@", "Hard"] === c1
			};
			{results, ToGitObject[$Repo, "master"] === c1, GitProperties[$Repo, "HeadBranch"], rrReadFile["a.txt"],
				Last[rrReflog["HEAD"]][[3]]}
		]]
	,
	{ConstantArray[True, 8], True, "master", "a1", "reset: moving to HEAD"}
	,
	TestID -> "reset-repo-Commits"
]


(* ::Subsection:: *)
(*ORIG_HEAD and the reflogs*)


(* As git reset does, GitResetRepo sets ORIG_HEAD to the commit HEAD was on, and logs the move in the reflogs of HEAD and
   its branch. A reset to the commit HEAD is on is logged in HEAD's reflog only. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2, masterLog},
			{c1, c2} = rrTwoCommits[];
			{
				GitResetRepo[$Repo, "HEAD~1"] === c1,
				ToGitObject[$Repo, "ORIG_HEAD"] === c2,
				Last[rrReflog["HEAD"]] === Last[rrReflog["refs/heads/master"]] === {GitSHA[c2], GitSHA[c1], "reset: moving to HEAD~1"},
				GitResetRepo[$Repo, "ORIG_HEAD", "Soft"] === c2,
				ToGitObject[$Repo, "ORIG_HEAD"] === c1,
				Last[rrReflog["HEAD"]] === Last[rrReflog["refs/heads/master"]] === {GitSHA[c1], GitSHA[c2], "reset: moving to ORIG_HEAD"},
				masterLog = rrReflog["refs/heads/master"];
				GitResetRepo[$Repo, c2, "Hard"] === c2,
				ToGitObject[$Repo, "ORIG_HEAD"] === c2,
				Last[rrReflog["HEAD"]] === {GitSHA[c2], GitSHA[c2], "reset: moving to " <> GitSHA[c2]},
				rrReflog["refs/heads/master"] === masterLog
			}
		]]
	,
	ConstantArray[True, 10]
	,
	TestID -> "reset-repo-OrigHeadAndReflog"
]


(* ::Subsection:: *)
(*Operations in progress*)


(* A reset ends a cherry-pick in progress, as git reset does, so that a "Hard" reset to HEAD aborts one which stopped on
   conflicts (git cherry-pick --abort). A "Soft" reset is refused while the index has conflicts. *)
VerificationTest[
	rrWithRepo[
		Module[{ours},
			ours = rrConflictedCherryPick[];
			{
				rrState[],
				Length[GitProperties[$Repo, "Conflicts"]],
				GitResetRepo[$Repo, "HEAD", "Soft"],
				rrState[],
				GitResetRepo[$Repo, "HEAD", "Hard"] === ours,
				rrState[],
				GitProperties[$Repo, "Conflicts"],
				rrGitFilesExist[{"CHERRY_PICK_HEAD", "MERGE_MSG"}],
				rrReadFile /@ {"c.txt", "d.txt"},
				rrStatus[],
				ToGitObject[$Repo, "master"] === ours
			}
		]]
	,
	{"CherryPick", 1, $Failed, "CherryPick", True, "None", {}, {False, False}, {"ours", "d0"}, <||>, True}
	,
	{GitResetRepo::unmerged}
	,
	TestID -> "reset-repo-AbortConflictedCherryPick"
]


(* A "Mixed" reset ends it too, and leaves the files of the working tree, with the conflict markers, as they are. So does
   one of a revert. *)
VerificationTest[
	Table[
		rrWithRepo[
			Module[{ours, conflicted},
				ours = rrConflictedCherryPick[];
				If[operation === "Revert",
					RenameFile[rrGitFile["CHERRY_PICK_HEAD"], rrGitFile["REVERT_HEAD"]];
					GitLink`Private`FlushRepoPropertiesCache[]];
				conflicted = rrReadFile["c.txt"];
				{
					rrState[],
					GitResetRepo[$Repo, "HEAD"] === ours,
					rrState[],
					rrGitFilesExist[{"CHERRY_PICK_HEAD", "REVERT_HEAD", "MERGE_MSG"}],
					rrReadFile["c.txt"] === conflicted,
					StringContainsQ[conflicted, "<<<<<<<"],
					rrReadFile["d.txt"],
					rrStatus[]
				}
			]],
		{operation, {"CherryPick", "Revert"}}]
	,
	{
		{"CherryPick", True, "None", {False, False, False}, True, True, "d1", <|"Modified" -> {"c.txt", "d.txt"}|>},
		{"Revert", True, "None", {False, False, False}, True, True, "d1", <|"Modified" -> {"c.txt", "d.txt"}|>}
	}
	,
	TestID -> "reset-repo-EndConflictedCherryPickAndRevert"
]


(* A merge which GitMerge left in progress ("AllowCommit" -> False), without conflicts. As git does, a "Soft" reset is
   refused in the middle of a merge, whose commit would then conclude it on another commit. A "Mixed" reset ends it, and
   leaves the merged files in the working tree. *)
VerificationTest[
	rrWithRepo[
		Module[{c0, feature, c1},
			rrWriteFile["f.txt", "f0"]; rrWriteFile["g.txt", "g0"];
			c0 = GitCommit[$Repo, "c0"];
			feature = GitCommit[$Repo, "feature", rrTree[<|"f.txt" -> "f1", "g.txt" -> "g0"|>], {GitSHA[c0]}];
			rrWriteFile["g.txt", "g1"];
			c1 = GitCommit[$Repo, "c1"];
			GitMerge[$Repo, feature, "AllowCommit" -> False, "AllowFastForward" -> False];
			{
				rrState[],
				rrStatus[],
				GitResetRepo[$Repo, "HEAD", "Soft"],
				rrState[],
				GitResetRepo[$Repo, "HEAD"] === c1,
				rrState[],
				rrGitFilesExist[{"MERGE_HEAD", "MERGE_MODE", "MERGE_MSG"}],
				rrReadFile /@ {"f.txt", "g.txt"},
				rrStatus[],
				ToGitObject[$Repo, "master"] === c1
			}
		]]
	,
	{"Merge", <|"IndexModified" -> {"f.txt"}|>, $Failed, "Merge", True, "None", {False, False, False}, {"f1", "g1"},
		<|"Modified" -> {"f.txt"}|>, True}
	,
	{GitResetRepo::unmerged}
	,
	TestID -> "reset-repo-EndMerge"
]


(* A merge which stopped on conflicts, as git merge leaves one (GitMerge doesn't): the conflicts of a cherry-pick, with
   MERGE_HEAD rather than CHERRY_PICK_HEAD, and the other files git merge writes. A "Hard" reset to HEAD aborts it, as git
   merge --abort does. *)
VerificationTest[
	rrWithRepo[
		Module[{ours},
			ours = rrConflictedCherryPick[];
			RenameFile[rrGitFile["CHERRY_PICK_HEAD"], rrGitFile["MERGE_HEAD"]];
			rrPutGitFile["MERGE_MODE", ""];
			rrPutGitFile["MERGE_RR", ""];
			rrPutGitFile["AUTO_MERGE", GitSHA[ours] <> "\n"];
			{
				rrState[],
				GitResetRepo[$Repo, "HEAD", "Soft"],
				rrGitFilesExist[{"MERGE_HEAD", "MERGE_MODE", "MERGE_MSG", "MERGE_RR", "AUTO_MERGE"}],
				GitResetRepo[$Repo, "HEAD", "Hard"] === ours,
				rrState[],
				rrGitFilesExist[{"MERGE_HEAD", "MERGE_MODE", "MERGE_MSG", "MERGE_RR", "AUTO_MERGE"}],
				rrReadFile /@ {"c.txt", "d.txt"},
				rrStatus[]
			}
		]]
	,
	{"Merge", $Failed, {True, True, True, True, True}, True, "None", {False, False, False, False, False}, {"ours", "d0"}, <||>}
	,
	{GitResetRepo::unmerged}
	,
	TestID -> "reset-repo-AbortConflictedMerge"
]


(* git merge --autostash keeps a stash of the local changes in MERGE_AUTOSTASH. git reset puts it on the stash list, so
   that it isn't lost, and so does GitResetRepo. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			{c1, c2} = rrTwoCommits[];
			rrPutGitFile["MERGE_HEAD", GitSHA[c1] <> "\n"];
			rrPutGitFile["MERGE_AUTOSTASH", GitSHA[c1] <> "\n"];
			{
				GitResetRepo[$Repo, "HEAD", "Hard"] === c2,
				rrState[],
				rrGitFilesExist[{"MERGE_HEAD", "MERGE_AUTOSTASH"}],
				ToGitObject[$Repo, "refs/stash"] === c1,
				Rest[Last[rrReflog["refs/stash"]]] === {GitSHA[c1], "autostash"}
			}
		]]
	,
	{True, "None", {False, False}, True, True}
	,
	TestID -> "reset-repo-MergeAutostash"
]


(* A cherry-pick or revert of several commits keeps the commits still to do in sequencer/todo. As git reset does, a reset
   ends the sequence when the commit in progress is the last one, and otherwise leaves the rest to git cherry-pick
   --continue. *)
VerificationTest[
	Table[
		rrWithRepo[
			Module[{c1, c2},
				rrWriteFile["a.txt", "a1"]; c1 = GitCommit[$Repo, "c1"];
				rrWriteFile["a.txt", "a2"]; c2 = GitCommit[$Repo, "c2"];
				CreateDirectory[rrGitFile["sequencer"]];
				rrPutGitFile["sequencer", "head", GitSHA[c1] <> "\n"];
				rrPutGitFile["sequencer", "todo", StringJoin[Table["pick " <> GitSHA[c1] <> " c1\n", picks]]];
				rrPutGitFile["CHERRY_PICK_HEAD", GitSHA[c1] <> "\n"];
				{GitResetRepo[$Repo, "HEAD", "Hard"] === c2, rrState[], rrGitFilesExist[{"CHERRY_PICK_HEAD", "sequencer"}]}
			]],
		{picks, {1, 2}}]
	,
	{{True, "None", {False, False}}, {True, "None", {False, True}}}
	,
	TestID -> "reset-repo-CherryPickSequence"
]


(* A rebase or a bisect stays in progress, as with git reset, which git rebase -i uses to edit commits. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			rrWriteFile["a.txt", "a1"]; c1 = GitCommit[$Repo, "c1"];
			rrWriteFile["a.txt", "a2"]; c2 = GitCommit[$Repo, "c2"];
			GitCheckoutReference[$Repo, c2];
			CreateDirectory[rrGitFile["rebase-merge"]];
			rrPutGitFile["rebase-merge", "head-name", "refs/heads/master\n"];
			rrPutGitFile["rebase-merge", "onto", GitSHA[c1] <> "\n"];
			rrPutGitFile["rebase-merge", "interactive", ""];
			rrPutGitFile["REBASE_HEAD", GitSHA[c2] <> "\n"];
			{
				rrState[],
				GitResetRepo[$Repo, "HEAD~1", "Soft"] === c1,
				rrState[],
				rrGitFilesExist[{"rebase-merge", "REBASE_HEAD"}],
				ToGitObject[$Repo, "master"] === c2,
				DeleteDirectory[rrGitFile["rebase-merge"], DeleteContents -> True];
				DeleteFile[rrGitFile["REBASE_HEAD"]];
				rrPutGitFile["BISECT_LOG", "git bisect start\n"];
				rrPutGitFile["BISECT_START", "master\n"];
				rrState[],
				GitResetRepo[$Repo, c2, "Hard"] === c2,
				rrState[],
				rrGitFilesExist[{"BISECT_LOG", "BISECT_START"}]
			}
		]]
	,
	{"RebaseInteractive", True, "RebaseInteractive", {True, True}, True, "Bisect", True, "Bisect", {True, True}}
	,
	TestID -> "reset-repo-RebaseAndBisectKept"
]


(* ::Subsection:: *)
(*HEAD*)


(* A detached HEAD moves, and the branches stay. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			rrWriteFile["a.txt", "a1"]; c1 = GitCommit[$Repo, "c1"];
			rrWriteFile["a.txt", "a2"]; c2 = GitCommit[$Repo, "c2"];
			GitCheckoutReference[$Repo, c2];
			{
				GitProperties[$Repo, "DetachedHeadQ"],
				GitResetRepo[$Repo, c1, "Hard"] === c1,
				GitProperties[$Repo, "DetachedHeadQ"],
				ToGitObject[$Repo, "HEAD"] === c1,
				ToGitObject[$Repo, "master"] === c2,
				rrReadFile["a.txt"],
				ToGitObject[$Repo, "ORIG_HEAD"] === c2,
				Last[rrReflog["HEAD"]] === {GitSHA[c2], GitSHA[c1], "reset: moving to " <> GitSHA[c1]}
			}
		]]
	,
	{True, True, True, True, True, "a1", True, True}
	,
	TestID -> "reset-repo-DetachedHead"
]


(* HEAD on a symbolic ref to a branch: the branch moves, and the symbolic refs stay. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			rrWriteFile["a.txt", "a1"]; c1 = GitCommit[$Repo, "c1"];
			rrWriteFile["a.txt", "a2"]; c2 = GitCommit[$Repo, "c2"];
			rrPutGitFile["refs", "heads", "alias", "ref: refs/heads/master\n"];
			rrPutGitFile["HEAD", "ref: refs/heads/alias\n"];
			{
				GitResetRepo[$Repo, c1, "Hard"] === c1,
				ToGitObject[$Repo, "master"] === c1,
				ReadString[rrGitFile["HEAD"]],
				ReadString[rrGitFile["refs", "heads", "alias"]],
				rrReadFile["a.txt"]
			}
		]]
	,
	{True, True, "ref: refs/heads/alias\n", "ref: refs/heads/master\n", "a1"}
	,
	TestID -> "reset-repo-SymbolicRefs"
]


(* With an unborn HEAD (as in a new repo), a reset to HEAD resets the index to no files, and with "Hard", removes the
   files that were added, as git reset does. HEAD stays unborn, and GitResetRepo returns None. *)
VerificationTest[
	rrWithRepo[
		{
			rrWriteFile["a.txt", "a"]; rrWriteFile["b.txt", "b"];
			rrPutFile["u.txt", "u"];
			GitResetRepo[$Repo, "HEAD", "Soft"],
			rrStatus[],
			GitResetRepo[$Repo, "HEAD"],
			rrStatus[],
			GitAdd[$Repo, rrFile["a.txt"]];
			GitResetRepo[$Repo, "@", "Hard"],
			rrReadFile /@ {"a.txt", "b.txt", "u.txt"},
			rrStatus[],
			GitResetRepo[$Repo, "master"],
			rrGitFilesExist[{"ORIG_HEAD", "logs"}],
			GitProperties[$Repo, "UnbornHeadQ"]
		}]
	,
	{
		None, <|"New" -> {"u.txt"}, "IndexNew" -> {"a.txt", "b.txt"}|>,
		None, <|"New" -> {"a.txt", "b.txt", "u.txt"}|>,
		None, {None, "b", "u"}, <|"New" -> {"b.txt", "u.txt"}|>,
		$Failed, {False, False}, True
	}
	,
	{GitResetRepo::badcommitish}
	,
	TestID -> "reset-repo-UnbornHead"
]


(* HEAD on a branch that doesn't exist yet (as after git checkout --orphan): a reset to a commit creates the branch there.
   As git does, it removes ORIG_HEAD, as HEAD was on no commit. *)
VerificationTest[
	rrWithRepo[
		Module[{c1},
			rrWriteFile["a.txt", "a1"]; c1 = GitCommit[$Repo, "c1"];
			rrPutGitFile["ORIG_HEAD", GitSHA[c1] <> "\n"];
			rrPutGitFile["HEAD", "ref: refs/heads/orphan\n"];
			{
				GitResetRepo[$Repo, "master", "Soft"] === c1,
				GitProperties[$Repo, "HeadBranch"],
				ToGitObject[$Repo, "orphan"] === c1,
				rrGitFilesExist[{"ORIG_HEAD"}],
				Last[rrReflog["refs/heads/orphan"]] === {StringRepeat["0", 40], GitSHA[c1], "reset: moving to master"}
			}
		]]
	,
	{True, "orphan", True, {False}, True}
	,
	TestID -> "reset-repo-UnbornBranch"
]


(* ::Subsection:: *)
(*The working tree*)


(* A "Hard" reset removes the files which the index has and the commit hasn't (like a new file that was added), and leaves
   untracked files alone, ignored or not, unless they are in the way of the commit's files, as git reset --hard does. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			rrWriteFile[".gitignore", "*.log\n"]; rrWriteFile["a.txt", "a1"];
			c1 = GitCommit[$Repo, "c1"];
			rrWriteFile["b.txt", "b2"];
			c2 = GitCommit[$Repo, "c2"];
			rrWriteFile["new.txt", "added"];
			rrPutFile["untracked.txt", "untracked"];
			rrPutFile["ignored.log", "ignored"];
			CreateDirectory[rrFile["dir"]];
			rrPutFile["dir", "u.txt", "untracked in a directory"];
			{
				GitResetRepo[$Repo, c1, "Hard"] === c1,
				rrReadFile /@ {"a.txt", "b.txt", "new.txt", "untracked.txt", "ignored.log"},
				rrReadFile["dir", "u.txt"],
				rrStatus[],
				rrPutFile["b.txt", "untracked b"];
				GitResetRepo[$Repo, c2, "Hard"] === c2,
				rrReadFile["b.txt"],
				rrStatus[]
			}
		]]
	,
	{
		True, {"a1", None, None, "untracked", "ignored"}, "untracked in a directory", <|"New" -> {"dir/", "untracked.txt"}|>,
		True, "b2", <|"New" -> {"dir/", "untracked.txt"}|>
	}
	,
	TestID -> "reset-repo-UntrackedFilesKept"
]


(* git reset --hard leaves the working trees of submodules alone: of one that the commit doesn't have, and of one that it
   has but the index hasn't. (libgit2's checkout deleted their directories, with any changes in them.) *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			rrWriteFile["a.txt", "a1"]; c1 = GitCommit[$Repo, "c1"];
			c2 = GitCommit[$Repo, "c2", GitWriteTree[{
					<|"Object" -> GitWriteBlob[$Repo, "a1"], "Name" -> "a.txt", "FileMode" -> "Blob"|>,
					<|"Object" -> c1, "Name" -> "sub", "FileMode" -> "Commit"|>}], {GitSHA[c1]}];
			CreateDirectory[rrFile["sub"]];
			rrPutFile["sub", "x.txt", "a file of the submodule"];
			{
				GitResetRepo[$Repo, c2, "Hard"] === c2,
				rrReadFile["sub", "x.txt"],
				GitResetRepo[$Repo, c1, "Hard"] === c1,
				rrReadFile["sub", "x.txt"]
			}
		]]
	,
	{True, "a file of the submodule", True, "a file of the submodule"}
	,
	TestID -> "reset-repo-SubmodulesKept"
]


(* A directory of tracked files which the commit has as a submodule: as git reset --hard does, the files are removed, and
   the submodule's directory is left, empty, so that the submodule isn't missing. *)
VerificationTest[
	rrWithRepo[
		Module[{c0, c1, c2},
			rrWriteFile["a.txt", "a1"]; c0 = GitCommit[$Repo, "c0"];
			c1 = GitCommit[$Repo, "c1", GitWriteTree[{
					<|"Object" -> GitWriteBlob[$Repo, "a1"], "Name" -> "a.txt", "FileMode" -> "Blob"|>,
					<|"Object" -> c0, "Name" -> "sub", "FileMode" -> "Commit"|>}], {GitSHA[c0]}];
			CreateDirectory[rrFile["sub"]];
			rrWriteFile["sub", "f.txt", "a file"];
			c2 = GitCommit[$Repo, "c2"];
			rrPutFile["sub", "f.txt", "a change"];
			{
				GitResetRepo[$Repo, c1, "Hard"] === c1,
				DirectoryQ[rrFile["sub"]],
				FileNames[All, rrFile["sub"]],
				rrStatus[]
			}
		]]
	,
	{True, True, {}, <||>}
	,
	TestID -> "reset-repo-DirectoryToSubmodule"
]


(* The directory of a submodule which the commit doesn't have is removed if it is empty (as it is if the submodule wasn't
   initialized), and so are its parents that are then empty, as git reset --hard does. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			rrWriteFile["a.txt", "a1"]; c1 = GitCommit[$Repo, "c1"];
			c2 = GitCommit[$Repo, "c2", GitWriteTree[{
					<|"Object" -> GitWriteBlob[$Repo, "a1"], "Name" -> "a.txt", "FileMode" -> "Blob"|>,
					<|"Object" -> GitWriteTree[{<|"Object" -> c1, "Name" -> "sub", "FileMode" -> "Commit"|>}], "Name" -> "libs",
						"FileMode" -> "Tree"|>}], {GitSHA[c1]}];
			GitResetRepo[$Repo, c2];
			CreateDirectory[rrFile["libs", "sub"], CreateIntermediateDirectories -> True];
			{
				GitResetRepo[$Repo, c1, "Hard"] === c1,
				DirectoryQ[rrFile["libs"]],
				rrStatus[]
			}
		]]
	,
	{True, False, <||>}
	,
	TestID -> "reset-repo-EmptySubmoduleRemoved"
]


(* ::Subsection:: *)
(*Refusals and bad arguments*)


(* In a bare repo, only a "Soft" reset is done: git refuses the others, which need an index. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			c1 = rrCommit[<|"a" -> "a1"|>, {}];
			c2 = rrCommit[<|"a" -> "a2"|>, {c1}];
			GitCreateBranch[$Repo, "master", c2];
			{
				GitResetRepo[$Repo, "master~1", "Mixed"],
				GitResetRepo[$Repo, "master~1", "Hard"],
				ToGitObject[$Repo, "master"] === c2,
				GitResetRepo[$Repo, "master~1", "Soft"] === c1,
				ToGitObject[$Repo, "HEAD"] === c1,
				ToGitObject[$Repo, "ORIG_HEAD"] === c2
			}
		], "Bare" -> True]
	,
	{$Failed, $Failed, True, True, True, True}
	,
	{GitResetRepo::barerepo, GitResetRepo::barerepo}
	,
	TestID -> "reset-repo-BareRepo"
]


(* As git does, nothing is reset while another program has the index locked. A "Soft" reset doesn't change the index. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			{c1, c2} = rrTwoCommits[];
			rrPutGitFile["index.lock", ""];
			{
				GitResetRepo[$Repo, c1, "Mixed"],
				GitResetRepo[$Repo, c1, "Hard"],
				ToGitObject[$Repo, "HEAD"] === c2,
				rrGitFilesExist[{"ORIG_HEAD"}],
				rrReadFile /@ {"a.txt", "b.txt"},
				GitResetRepo[$Repo, c1, "Soft"] === c1,
				DeleteFile[rrGitFile["index.lock"]];
				rrStatus[]
			}
		]]
	,
	{$Failed, $Failed, True, {False}, {"a-staged", "b-unstaged"}, True,
		<|"Modified" -> {"b.txt"}, "IndexNew" -> {"c.txt"}, "IndexModified" -> {"a.txt", "b.txt"}|>}
	,
	{GitResetRepo::cantwriteindex, GitResetRepo::cantwriteindex}
	,
	TestID -> "reset-repo-IndexLocked"
]


(* The messages give the details of what failed with the index, which General::noindex and General::cantwriteindex have
   no place for *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2, locked, corrupt},
			{c1, c2} = rrTwoCommits[];
			rrPutGitFile["index.lock", ""];
			locked = rrMessageTexts[GitResetRepo[$Repo, c1, "Hard"]];
			DeleteFile[rrGitFile["index.lock"]];
			rrPutGitFile["index", "This is not an index, but it is longer than the checksum at the end of one."];
			corrupt = rrMessageTexts[GitResetRepo[$Repo, c1, "Hard"]];
			{
				MatchQ[locked, {{"cantwriteindex", text_String}} /;
					StringStartsQ[text, "GitResetRepo failed to update the index with the error \"the index is locked: "] &&
					StringEndsQ[text, "index.lock exists\"."]],
				MatchQ[corrupt, {{"noindex", text_String}} /;
					StringStartsQ[text, "GitResetRepo failed to read the index with the error \""] &&
					!StringContainsQ[text, "the index could not be read"]],
				ToGitObject[$Repo, "HEAD"] === c2,
				rrReadFile /@ {"a.txt", "b.txt", "c.txt"}
			}
		]]
	,
	{True, True, True, {"a-staged", "b-unstaged", "c2"}}
	,
	{GitResetRepo::cantwriteindex, GitResetRepo::noindex}
	,
	TestID -> "reset-repo-IndexMessages"
]


(* libgit2 doesn't support sparse checkouts: it would clear the skip-worktree bits that git reset keeps, so that the files
   outside of the sparse checkout would look deleted, and a hard reset would write them. So a "Mixed" or "Hard" reset
   is refused, and changes nothing, where core.sparseCheckout is true, ... *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2, index, result},
			{c1, c2} = rrTwoCommits[];
			With[{stream = OpenAppend[rrGitFile["config"]]},
				WriteString[stream, "[core]\n\tsparseCheckout = true\n"]; Close[stream]];
			index = BinaryReadList[rrGitFile["index"]];
			{
				rrMessageTexts[result = {GitResetRepo[$Repo, c1, "Mixed"], GitResetRepo[$Repo, c1, "hard"]}],
				result,
				ToGitObject[$Repo, "HEAD"] === c2,
				rrGitFilesExist[{"ORIG_HEAD"}],
				BinaryReadList[rrGitFile["index"]] === index,
				rrReadFile /@ {"a.txt", "b.txt", "c.txt"},
				GitResetRepo[$Repo, c1, "Soft"] === c1,
				BinaryReadList[rrGitFile["index"]] === index
			}
		]]
	,
	{
		{
			{"sparse", "A \"Mixed\" reset can't be done in a sparse checkout (where core.sparseCheckout is true, or index " <>
				"entries have the skip-worktree bit), as GitResetRepo can't keep the skip-worktree bits. Use git reset instead."},
			{"sparse", "A \"Hard\" reset can't be done in a sparse checkout (where core.sparseCheckout is true, or index " <>
				"entries have the skip-worktree bit), as GitResetRepo can't keep the skip-worktree bits. Use git reset instead."}
		},
		{$Failed, $Failed}, True, {False}, True, {"a-staged", "b-unstaged", "c2"}, True, True
	}
	,
	{GitResetRepo::sparse, GitResetRepo::sparse}
	,
	TestID -> "reset-repo-SparseCheckoutConfig"
]


(* ... or where index entries have the skip-worktree bit, as those outside of a sparse checkout have, even when
   core.sparseCheckout isn't set (git update-index --skip-worktree). Here c.txt is outside, and not in the working tree. *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2, index},
			{c1, c2} = rrTwoCommits[];
			rrSetSkipWorktree[{"c.txt"}];
			DeleteFile[rrFile["c.txt"]];
			index = BinaryReadList[rrGitFile["index"]];
			{
				GitResetRepo[$Repo, c1, "Mixed"],
				GitResetRepo[$Repo, "HEAD", "Hard"],
				ToGitObject[$Repo, "HEAD"] === c2,
				BinaryReadList[rrGitFile["index"]] === index,
				rrReadFile /@ {"a.txt", "b.txt", "c.txt"},
				GitResetRepo[$Repo, c1, "Soft"] === c1,
				ToGitObject[$Repo, "master"] === c1,
				BinaryReadList[rrGitFile["index"]] === index,
				rrReadFile /@ {"a.txt", "b.txt", "c.txt"}
			}
		]]
	,
	{$Failed, $Failed, True, True, {"a-staged", "b-unstaged", None}, True, True, True, {"a-staged", "b-unstaged", None}}
	,
	{GitResetRepo::sparse, GitResetRepo::sparse}
	,
	TestID -> "reset-repo-SkipWorktree"
]


(* A file marked as assume-unchanged (git update-index --assume-unchanged) can have changes that git doesn't look for.
   git reset --hard overwrites them where the target has the file as the index has it, but otherwise refuses to change
   the file, and so does a "Hard" GitResetRepo, which then changes nothing. Here b.txt has changes, and c.txt is
   unchanged (a "Mixed" reset doesn't touch the working tree, and doesn't look). *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2, index},
			{c1, c2} = rrTwoCommits[];
			rrSetAssumeUnchanged[{"b.txt", "c.txt"}];
			index = BinaryReadList[rrGitFile["index"]];
			{
				rrMessageTexts[GitResetRepo[$Repo, c1, "Hard"]],
				ToGitObject[$Repo, "HEAD"] === c2,
				rrGitFilesExist[{"ORIG_HEAD"}],
				BinaryReadList[rrGitFile["index"]] === index,
				rrReadFile /@ {"a.txt", "b.txt", "c.txt"},
				(* the target has b.txt and c.txt as the index has them, so they are reset, and keep the bit *)
				GitResetRepo[$Repo, "HEAD", "Hard"] === c2,
				rrReadFile /@ {"a.txt", "b.txt", "c.txt"},
				rrAssumeUnchanged[],
				(* now that they have no changes, the target can change them *)
				GitResetRepo[$Repo, c1, "Hard"] === c1,
				rrReadFile /@ {"a.txt", "b.txt", "c.txt"},
				rrAssumeUnchanged[],
				rrStatus[]
			}
		]]
	,
	{
		{{"notuptodate", "The \"Hard\" reset was not done, as it would overwrite changes to \"b.txt\", a file marked as " <>
			"assume-unchanged (git reset --hard refuses this too). Clear the mark with 'git update-index " <>
			"--no-assume-unchanged' to see the changes, and commit or discard them first."}},
		True, {False}, True, {"a-staged", "b-unstaged", "c2"},
		True, {"a2", "b2", "c2"}, {"b.txt", "c.txt"},
		True, {"a1", "b1", None}, {}, <||>
	}
	,
	{GitResetRepo::notuptodate}
	,
	TestID -> "reset-repo-AssumeUnchanged"
]


(* A file marked as assume-unchanged which is missing has no changes to lose, as in git, but a directory in its place
   does *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2, refused},
			{c1, c2} = rrTwoCommits[];
			rrSetAssumeUnchanged[{"b.txt", "c.txt"}];
			DeleteFile[rrFile["b.txt"]];
			DeleteFile[rrFile["c.txt"]];
			CreateDirectory[rrFile["c.txt"]];
			rrPutFile["c.txt", "d.txt", "d"];
			refused = {rrMessageTexts[GitResetRepo[$Repo, c1, "Hard"]], ToGitObject[$Repo, "HEAD"] === c2,
				rrReadFile["c.txt", "d.txt"]};
			DeleteDirectory[rrFile["c.txt"], DeleteContents -> True];
			{
				refused,
				GitResetRepo[$Repo, c1, "Hard"] === c1,
				rrReadFile /@ {"a.txt", "b.txt", "c.txt"},
				rrStatus[]
			}
		]]
	,
	{
		{{{"notuptodate", _String?(StringContainsQ["\"c.txt\""])}}, True, "d"},
		True, {"a1", "b1", None}, <||>
	}
	,
	{GitResetRepo::notuptodate}
	,
	SameTest -> MatchQ,
	TestID -> "reset-repo-AssumeUnchangedMissing"
]


(* What isn't a commit, or a mode *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2},
			{c1, c2} = rrTwoCommits[];
			{
				GitResetRepo[$Repo, "nonexistent"],
				GitResetRepo[$Repo, "HEAD^{tree}", "Hard"],
				GitResetRepo[$Repo, "HEAD", "Medium"],
				GitResetRepo[$Repo, "HEAD", Hard],
				ToGitObject[$Repo, "HEAD"] === c2,
				rrGitFilesExist[{"ORIG_HEAD"}],
				rrReadFile /@ {"a.txt", "b.txt"},
				rrStatus[]
			}
		]]
	,
	{$Failed, $Failed, $Failed, $Failed, True, {False}, {"a-staged", "b-unstaged"},
		<|"Modified" -> {"b.txt"}, "IndexModified" -> {"a.txt"}|>}
	,
	{GitResetRepo::badcommitish, GitResetRepo::badcommitish, GitResetRepo::badmode, GitResetRepo::badmode}
	,
	TestID -> "reset-repo-BadCommitOrMode"
]


(* A NUL would end the string that libgit2 gets, so "HEAD\0x" isn't taken for HEAD, even on an unborn HEAD *)
VerificationTest[
	rrWithRepo[
		Module[{c1, c2, unborn},
			{c1, c2} = rrTwoCommits[];
			unborn = rrWithRepo[rrWriteFile["a.txt", "a"]; GitResetRepo[$Repo, "HEAD" <> FromCharacterCode[0], "Hard"]];
			{
				GitResetRepo[$Repo, "HEAD" <> FromCharacterCode[0] <> "x", "Hard"],
				unborn,
				ToGitObject[$Repo, "HEAD"] === c2,
				rrGitFilesExist[{"ORIG_HEAD"}],
				rrReadFile /@ {"a.txt", "b.txt"}
			}
		]]
	,
	{$Failed, $Failed, True, {False}, {"a-staged", "b-unstaged"}}
	,
	{GitResetRepo::badcommitish, GitResetRepo::badcommitish}
	,
	TestID -> "reset-repo-NulInRev"
]


(* The message shows the mode in InputForm, so that a symbol or a string such as "" or " hard" can be told from a mode's
   name *)
VerificationTest[
	rrWithRepo[
		rrTwoCommits[];
		Flatten[rrMessageTexts[GitResetRepo[$Repo, "HEAD", #]]& /@ {Hard, " hard"}, 1]]
	,
	{
		{"badmode", "Hard is not a reset mode. Use \"Soft\", \"Mixed\" or \"Hard\"."},
		{"badmode", "\" hard\" is not a reset mode. Use \"Soft\", \"Mixed\" or \"Hard\"."}
	}
	,
	{GitResetRepo::badmode, GitResetRepo::badmode}
	,
	TestID -> "reset-repo-BadModeMessage"
]


VerificationTest[
	rrWithRepo[{GitResetRepo[$Repo], GitResetRepo[$Repo, 1]}]
	,
	{$Failed, $Failed}
	,
	{GitResetRepo::invalidarguments, GitResetRepo::invalidarguments}
	,
	TestID -> "reset-repo-InvalidArguments"
]


VerificationTest[
	rrWithRepo[{GitResetRepo[$RepoDirectory, "HEAD"], GitResetRepo[$Repo, "HEAD", "Hard", "extra"]}]
	,
	{$Failed, $Failed}
	,
	{GitResetRepo::invalidarguments, GitResetRepo::invalidarguments}
	,
	TestID -> "reset-repo-InvalidArgumentsNotARepo"
]


(* ::Subsection:: *)
(*Compared with git reset*)


(* ::Text:: *)
(*Where git 2.24 or later is installed, these tests make repos with git, and compare what git reset does to one copy with what GitResetRepo does to another. (git reset ends a sequence of cherry-picks since git 2.24.) The Wolfram Engine images that CI tests in have no git, so CI installs it for the tests in 15.0, and sets GITLINK_TEST_REQUIRE_GIT there, so that they fail without it.*)


(* {major, minor} of git --version, or None *)
$rrGitVersion = Replace[Quiet[RunProcess[{"git", "--version"}]], {
	KeyValuePattern[{"ExitCode" -> 0, "StandardOutput" -> out_String}] :>
		First[StringCases[out, "git version " ~~ major:DigitCharacter.. ~~ "." ~~ minor:DigitCharacter.. :>
			FromDigits /@ {major, minor}, 1], None],
	_ -> None}];
$rrGitInstalled = MatchQ[$rrGitVersion, {major_, minor_} /; major > 2 || major == 2 && minor >= 24];
(* git sparse-checkout (git 2.25), and its sparse index (git 2.32) *)
rrGitAtLeast[version_List] := $rrGitInstalled && Order[$rrGitVersion, version] < 1;
If[!$rrGitInstalled, Print["git 2.24 or later is not installed (", $rrGitVersion, "): the comparisons with git reset are skipped."]];


(* So that the comparisons can't stop running unnoticed where they are to run (as in CI), GITLINK_TEST_REQUIRE_GIT
   requires git, at a version that runs all of them. *)
If[Environment["GITLINK_TEST_REQUIRE_GIT"] === "1",
	VerificationTest[
		{$rrGitVersion, rrGitAtLeast[{2, 32}]}
		,
		{_, True}
		,
		SameTest -> MatchQ,
		TestID -> "reset-repo-GitRequired"
	]
]

rrGit[dir_String, args__String] := RunProcess[{"git", "-c", "core.editor=true", "-C", dir, args}];
(* a git command which is to succeed *)
rrGitDo[dir_String, args__String] :=
	With[{result = rrGit[dir, args]},
		If[result["ExitCode"] =!= 0, Print["git ", StringRiffle[{args}], " failed: ", result["StandardError"]]];
		result["StandardOutput"]];
rrGitWrite[dir_String, path_String, content_String] := Export[FileNameJoin[{dir, path}], content, "Text"];

(* Repos made with git in dir, in the states to compare a reset in *)
rrGitRepo["dirty", dir_] := (
	rrGitDo[dir, "init", "-q"];
	rrGitWrite[dir, ".gitignore", "*.log\n"]; rrGitWrite[dir, "a.txt", "a1"]; rrGitWrite[dir, "b.txt", "b1"];
	rrGitDo[dir, "add", "-A"]; rrGitDo[dir, "commit", "-q", "-m", "c1"];
	rrGitWrite[dir, "a.txt", "a2"]; rrGitWrite[dir, "b.txt", "b2"]; rrGitWrite[dir, "c.txt", "c2"];
	rrGitDo[dir, "add", "-A"]; rrGitDo[dir, "commit", "-q", "-m", "c2"];
	rrGitWrite[dir, "a.txt", "a-staged"]; rrGitWrite[dir, "new.txt", "new"]; rrGitDo[dir, "add", "a.txt", "new.txt"];
	rrGitWrite[dir, "b.txt", "b-unstaged"]; rrGitWrite[dir, "u.txt", "untracked"]; rrGitWrite[dir, "i.log", "ignored"]);
(* master and feature change f.txt, and feature adds h.txt *)
rrGitRepo["branches", dir_] := (
	rrGitDo[dir, "init", "-q"];
	rrGitWrite[dir, "f.txt", "base"]; rrGitWrite[dir, "g.txt", "g0"];
	rrGitDo[dir, "add", "-A"]; rrGitDo[dir, "commit", "-q", "-m", "base"];
	rrGitDo[dir, "checkout", "-q", "-b", "feature"];
	rrGitWrite[dir, "f.txt", "theirs"]; rrGitWrite[dir, "h.txt", "h"];
	rrGitDo[dir, "add", "-A"]; rrGitDo[dir, "commit", "-q", "-m", "feature"];
	rrGitDo[dir, "checkout", "-q", "master"];
	rrGitWrite[dir, "f.txt", "ours"]; rrGitWrite[dir, "g.txt", "g1"];
	rrGitDo[dir, "add", "-A"]; rrGitDo[dir, "commit", "-q", "-m", "ours"];
	rrGitWrite[dir, "u.txt", "untracked"]);
rrGitRepo["merge", dir_] := (rrGitRepo["branches", dir]; rrGit[dir, "merge", "feature"]);
rrGitRepo["cherry-pick", dir_] := (rrGitRepo["branches", dir]; rrGit[dir, "cherry-pick", "feature"]);
rrGitRepo["revert", dir_] := (rrGitRepo["branches", dir]; rrGit[dir, "revert", "feature"]; rrGitWrite[dir, "g.txt", "local"]);
(* the stash of the local change to g.txt stays in MERGE_AUTOSTASH *)
rrGitRepo["autostash", dir_] := (rrGitRepo["branches", dir]; rrGitWrite[dir, "g.txt", "local"]; rrGit[dir, "merge", "--autostash", "feature"]);
(* a cherry-pick of the two commits of feature, which stops on the first *)
rrGitRepo["cherry-picks", dir_] := (
	rrGitRepo["branches", dir];
	rrGitDo[dir, "checkout", "-q", "feature"];
	rrGitWrite[dir, "k.txt", "k"]; rrGitDo[dir, "add", "k.txt"]; rrGitDo[dir, "commit", "-q", "-m", "k"];
	rrGitDo[dir, "checkout", "-q", "master"];
	rrGit[dir, "cherry-pick", "master..feature"]);
(* the same, which stops on the last *)
rrGitRepo["cherry-picks-last", dir_] := (
	rrGitRepo["branches", dir];
	rrGitDo[dir, "checkout", "-q", "-b", "other", "master~1"];
	rrGitWrite[dir, "k.txt", "k"]; rrGitDo[dir, "add", "k.txt"]; rrGitDo[dir, "commit", "-q", "-m", "k"];
	rrGitDo[dir, "checkout", "-q", "master"];
	rrGit[dir, "cherry-pick", "other", "feature"]);
rrGitRepo["rebase", dir_] := (rrGitRepo["branches", dir]; rrGitDo[dir, "checkout", "-q", "feature"]; rrGit[dir, "rebase", "master"]);
rrGitRepo["detached", dir_] := (rrGitRepo["branches", dir]; rrGitDo[dir, "checkout", "-q", "--detach", "feature"]; rrGitWrite[dir, "f.txt", "changed"]);
rrGitRepo["unborn", dir_] := (
	rrGitDo[dir, "init", "-q"];
	rrGitWrite[dir, "a.txt", "a"]; rrGitWrite[dir, "b.txt", "b"]; rrGitDo[dir, "add", "-A"];
	rrGitWrite[dir, "u.txt", "u"]);
(* A sparse checkout of in/, which leaves out/b.txt out of the working tree, with the skip-worktree bit in the index *)
rrGitRepo["sparse", dir_] := (
	rrGitDo[dir, "init", "-q"];
	CreateDirectory[FileNameJoin[{dir, #}]]& /@ {"in", "out"};
	rrGitWrite[dir, "in/a.txt", "a1"]; rrGitWrite[dir, "out/b.txt", "b1"]; rrGitWrite[dir, "top.txt", "t1"];
	rrGitDo[dir, "add", "-A"]; rrGitDo[dir, "commit", "-q", "-m", "c1"];
	rrGitWrite[dir, "in/a.txt", "a2"]; rrGitWrite[dir, "out/b.txt", "b2"]; rrGitWrite[dir, "top.txt", "t2"];
	rrGitDo[dir, "add", "-A"]; rrGitDo[dir, "commit", "-q", "-m", "c2"];
	rrGitDo[dir, "sparse-checkout", "init", "--cone"]; rrGitDo[dir, "sparse-checkout", "set", "in"];
	rrGitWrite[dir, "in/a.txt", "a-unstaged"]; rrGitWrite[dir, "top.txt", "t-staged"]; rrGitDo[dir, "add", "top.txt"]);
(* the same with a sparse index, which has out/ as a single entry *)
rrGitRepo["sparse-index", dir_] := (rrGitRepo["sparse", dir]; rrGitDo[dir, "sparse-checkout", "init", "--cone", "--sparse-index"]);
(* the skip-worktree bit without a sparse checkout *)
rrGitRepo["skip-worktree", dir_] := (rrGitRepo["dirty", dir]; rrGitDo[dir, "update-index", "--skip-worktree", "b.txt"]);
(* a sparse checkout that has no file with the skip-worktree bit (yet) *)
rrGitRepo["sparse-config", dir_] := (rrGitRepo["dirty", dir]; rrGitDo[dir, "config", "core.sparseCheckout", "true"]);
(* files marked as assume-unchanged: b.txt, which has changes, and c.txt, which hasn't *)
rrGitRepo["assume-unchanged", dir_] := (rrGitRepo["dirty", dir]; rrGitDo[dir, "update-index", "--assume-unchanged", "b.txt", "c.txt"]);
(* files marked as assume-unchanged that have no changes: a.txt (whose change is staged), c.txt, new.txt (which only the
   index has), and b.txt, which is missing *)
rrGitRepo["assume-unchanged-clean", dir_] := (
	rrGitRepo["dirty", dir];
	rrGitDo[dir, "update-index", "--assume-unchanged", "a.txt", "b.txt", "c.txt", "new.txt"];
	DeleteFile[FileNameJoin[{dir, "b.txt"}]]);

(* What a reset can change in a repo, as git sees it *)
$rrOperationFiles = {"MERGE_HEAD", "MERGE_MODE", "MERGE_MSG", "MERGE_AUTOSTASH", "AUTO_MERGE", "CHERRY_PICK_HEAD", "REVERT_HEAD", "REBASE_HEAD",
	"rebase-merge", "rebase-apply", "sequencer"};
rrGitState[dir_String] := <|
	"HEAD" -> rrGit[dir, "rev-parse", "-q", "--verify", "HEAD"]["StandardOutput"],
	"HeadRef" -> rrGit[dir, "symbolic-ref", "-q", "HEAD"]["StandardOutput"],
	"ORIG_HEAD" -> rrGit[dir, "rev-parse", "-q", "--verify", "ORIG_HEAD"]["StandardOutput"],
	"Branches" -> rrGit[dir, "for-each-ref", "--format=%(refname) %(objectname)"]["StandardOutput"],
	(* with S for the entries that have the skip-worktree bit, and h for those marked as assume-unchanged *)
	"Index" -> rrGit[dir, "ls-files", "-s", "-v"]["StandardOutput"],
	"Status" -> rrGit[dir, "--no-optional-locks", "status", "--porcelain", "--untracked-files=all", "--ignored"]["StandardOutput"],
	"Files" -> Association[
		(FileNameDrop[#, FileNameDepth[dir]] -> ReadString[#])& /@
			Select[FileNames[All, dir, Infinity], !DirectoryQ[#] && !StringContainsQ[#, ".git" <> $PathnameSeparator]&]],
	"OperationFiles" -> Select[$rrOperationFiles, FileExistsQ[FileNameJoin[{dir, ".git", #}]]&],
	"Reflogs" -> (rrReflogOf[FileNameJoin[{dir, ".git"}], #]& /@ {"HEAD", "refs/heads/master", "refs/heads/feature"}),
	"Stashes" -> rrReflogOf[FileNameJoin[{dir, ".git"}], "refs/stash"]
|>;

(* Resets a copy of a repo of gitRepo with git reset, and another with GitResetRepo, and gives True if both succeed or
   both fail, with the same results, or else what differs. *)
rrCompareWithGitReset[repo_String, rev_String, mode_String] :=
	Module[{dir, gitDir, gitLinkDir, gitResult, gitLinkResult, gitLinkRepo, gitStateAfter, gitLinkStateAfter},
		dir = FileNameJoin[{$rrTestRoot, "git-" <> ToString[++$rrCount]}];
		gitDir = dir <> "-git";
		gitLinkDir = dir <> "-gitlink";
		CreateDirectory[gitDir];
		rrGitRepo[repo, gitDir];
		CopyDirectory[gitDir, gitLinkDir];
		gitResult = rrGit[gitDir, "reset", "--" <> ToLowerCase[mode], rev, "--"]["ExitCode"] === 0;
		gitLinkRepo = GitOpen[gitLinkDir];
		gitLinkResult = Quiet[GitResetRepo[gitLinkRepo, rev, mode]] =!= $Failed;
		GitClose[gitLinkRepo];
		gitStateAfter = rrGitState[gitDir];
		gitLinkStateAfter = rrGitState[gitLinkDir];
		Quiet[DeleteDirectory[#, DeleteContents -> True]& /@ {gitDir, gitLinkDir}];
		If[gitResult === gitLinkResult && gitStateAfter === gitLinkStateAfter,
			True,
			{repo, rev, mode, "git" -> gitResult, "GitLink" -> gitLinkResult,
				Select[Keys[gitStateAfter], gitStateAfter[#] =!= gitLinkStateAfter[#]&],
				gitStateAfter, gitLinkStateAfter}]
	];

(* Gives True if GitResetRepo fails on a repo of rrGitRepo with the message tag, and changes nothing that git sees, or
   else what it did *)
rrGitResetRepoRefused[repo_String, rev_String, mode_String, tag_String] :=
	Module[{dir, before, index, gitLinkRepo, messages = {}, result, after},
		dir = FileNameJoin[{$rrTestRoot, "git-" <> ToString[++$rrCount]}];
		CreateDirectory[dir];
		rrGitRepo[repo, dir];
		before = rrGitState[dir];
		index = BinaryReadList[FileNameJoin[{dir, ".git", "index"}]];
		gitLinkRepo = GitOpen[dir];
		result = Internal`HandlerBlock[{"Message", AppendTo[messages, #]&}, Quiet[GitResetRepo[gitLinkRepo, rev, mode]]];
		GitClose[gitLinkRepo];
		messages = Cases[messages, Hold[Message[MessageName[GitResetRepo, t_String], ___], _] :> t];
		after = Append[rrGitState[dir], "IndexFile" -> BinaryReadList[FileNameJoin[{dir, ".git", "index"}]]];
		Quiet[DeleteDirectory[dir, DeleteContents -> True]];
		If[result === $Failed && messages === {tag} && after === Append[before, "IndexFile" -> index],
			True,
			{repo, rev, mode, result, messages, Select[Keys[after], after[#] =!= Lookup[before, #, index]&]}]
	];


If[$rrGitInstalled,
	VerificationTest[
		Flatten[{
			Table[rrCompareWithGitReset["dirty", rev, mode], {rev, {"HEAD~1", "HEAD"}}, {mode, {"Soft", "Mixed", "Hard"}}],
			Table[rrCompareWithGitReset["unborn", "HEAD", mode], {mode, {"Soft", "Mixed", "Hard"}}]
		}]
		,
		ConstantArray[True, 9]
		,
		TestID -> "reset-repo-GitResetLocalChanges"
	]
]


If[$rrGitInstalled,
	VerificationTest[
		Flatten[Table[rrCompareWithGitReset[repo, rev, mode],
			{repo, {"merge", "cherry-pick", "revert", "autostash", "cherry-picks", "cherry-picks-last"}}, {rev, {"HEAD", "HEAD~1"}},
			{mode, {"Soft", "Mixed", "Hard"}}]]
		,
		ConstantArray[True, 36]
		,
		TestID -> "reset-repo-GitResetConflicts"
	]
]


If[$rrGitInstalled,
	VerificationTest[
		Flatten[{
			Table[rrCompareWithGitReset["rebase", rev, mode], {rev, {"HEAD", "feature"}}, {mode, {"Soft", "Mixed", "Hard"}}],
			Table[rrCompareWithGitReset["detached", rev, mode], {rev, {"master", "HEAD~1"}}, {mode, {"Soft", "Mixed", "Hard"}}]
		}]
		,
		ConstantArray[True, 12]
		,
		TestID -> "reset-repo-GitResetRebaseAndDetachedHead"
	]
]


(* git reset --hard refuses to overwrite the changes to a file marked as assume-unchanged, unless the target has the
   file as the index has it, and so does GitResetRepo *)
If[$rrGitInstalled,
	VerificationTest[
		Flatten[Table[rrCompareWithGitReset[repo, rev, mode],
			{repo, {"assume-unchanged", "assume-unchanged-clean"}}, {rev, {"HEAD", "HEAD~1"}}, {mode, {"Soft", "Mixed", "Hard"}}]]
		,
		ConstantArray[True, 12]
		,
		TestID -> "reset-repo-GitResetAssumeUnchanged"
	]
]


(* libgit2 doesn't support sparse checkouts, so GitResetRepo refuses a "Mixed" or "Hard" reset in one, where git reset
   keeps the skip-worktree bits (and leaves the files that have them out of the working tree). It changes nothing then.
   A "Soft" reset does what git's does. *)
If[rrGitAtLeast[{2, 25}],
	VerificationTest[
		Flatten[{
			Table[rrGitResetRepoRefused[repo, rev, mode, "sparse"],
				{repo, {"sparse", "skip-worktree", "sparse-config"}}, {rev, {"HEAD", "HEAD~1"}}, {mode, {"Mixed", "Hard"}}],
			Table[rrCompareWithGitReset[repo, "HEAD~1", "Soft"], {repo, {"sparse", "skip-worktree", "sparse-config"}}]
		}]
		,
		ConstantArray[True, 15]
		,
		TestID -> "reset-repo-GitResetSparseCheckout"
	]
]


(* libgit2 can't read a sparse index, so GitResetRepo fails in any mode with a sparse index, and changes nothing *)
If[rrGitAtLeast[{2, 32}],
	VerificationTest[
		Table[rrGitResetRepoRefused["sparse-index", "HEAD~1", mode, "noindex"], {mode, {"Soft", "Mixed", "Hard"}}]
		,
		{True, True, True}
		,
		TestID -> "reset-repo-GitResetSparseIndex"
	]
]


Quiet[DeleteDirectory[$rrTestRoot, DeleteContents->True]];


EndTestSection[]
