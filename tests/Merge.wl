(* ::Package:: *)

BeginTestSection["Merge"]


Needs["GitLink`"];
$TestRepos = FileNameJoin[{If[StringQ[$GitLinkTestDirectory], $GitLinkTestDirectory, NotebookDirectory[]], "repos"}];
$MergeTestRoot = FileNameJoin[{$TemporaryDirectory, "commits-merges-tests"}];
Quiet[DeleteDirectory[$MergeTestRoot, DeleteContents->True]];
Quiet[CreateDirectory[$MergeTestRoot]];
$MergeRepoCount = 0;

(* Evaluates code with $Repo set to a new repo in $RepoDirectory, and deletes the repo afterwards. *)
SetAttributes[withRepo, HoldFirst];
withRepo[code_, opts___] :=
	Block[{$RepoDirectory, $Repo, result},
		$RepoDirectory = FileNameJoin[{$MergeTestRoot, "commits-merges-" <> ToString[++$MergeRepoCount]}];
		Quiet[DeleteDirectory[$RepoDirectory, DeleteContents->True]];
		$Repo = GitInit[$RepoDirectory, opts];
		result = CheckAbort[code, $Aborted];
		GitClose[$Repo];
		Quiet[DeleteDirectory[$RepoDirectory, DeleteContents->True]];
		result
	];

(* Commits that don't touch HEAD, the index or the working tree: files is an Association of file names and contents. *)
tree[files_Association] :=
	GitWriteTree[KeyValueMap[<|"Object" -> GitWriteBlob[$Repo, #2], "Name" -> #1, "FileMode" -> "Blob"|>&, files]];
commit[files_Association, parents_List, opts___] :=
	GitCommit[$Repo, "commit", tree[files], GitSHA /@ parents, opts];
files[c_GitObject] :=
	Association[#["Name"] -> GitReadBlob[#["Object"]]& /@ GitExpandTree[c]];

(* The SHA of a commit with the given (ASCII) contents. This doesn't use StringToByteArray, or Hash of a string: for strings
   that contain a character 0 and whose length is a multiple of 8, they overwrite other memory of the kernel (in Wolfram
   12.1.1 to 15.0), which then crashed in a later test in about 1 of 70 runs. *)
commitSHA[raw_String] :=
	Hash[ByteArray[Join[ToCharacterCode["commit " <> ToString[StringLength[raw]]], {0}, ToCharacterCode[raw]]], "SHA1", "HexString"];

(* For the working tree *)
writeFile[name_String, content_String] :=
	(Export[FileNameJoin[{$RepoDirectory, name}], content, "Text"]; GitAdd[$Repo, FileNameJoin[{$RepoDirectory, name}]]);
readFile[name_String] := ReadString[FileNameJoin[{$RepoDirectory, name}]];

(* Quiets the messages of the default conflict handling, for conflicts that it doesn't resolve *)
SetAttributes[quietConflictHandlers, HoldAll];
quietConflictHandlers[expr_] :=
	Quiet[expr, {GitLink`Private`handleConflicts::noconfunc, GitLink`Private`handleConflicts::noancfile}];


(* ::Subsection:: *)
(*Merges*)


VerificationTest[
	withRepo[
		Module[{base, ours, theirs, merged},
			base = commit[<|"a" -> "a0", "b" -> "b0"|>, {}];
			ours = commit[<|"a" -> "a1", "b" -> "b0"|>, {base}];
			theirs = commit[<|"a" -> "a0", "b" -> "b1"|>, {base}];
			merged = GitMerge[$Repo, {ours, theirs}, None];
			{files[merged], merged["Parents"] === {ours, theirs}}
		], "Bare" -> True]
	,
	{<|"a" -> "a1", "b" -> "b1"|>, True}
	,
	TestID -> "commits-merges-TwoWayMerge"
]


(* An octopus merge of heads which forked from master at different points: master is m5 -> m8 (edits f) -> m10 (edits g),
   A forks at m5, and B forks at m8. Each step needs its own merge base, or A reverts the edits of m8. *)
VerificationTest[
	withRepo[
		Module[{m5, m8, m10, a, b, merged},
			m5 = commit[<|"a" -> "a0", "b" -> "b0", "c" -> "c0", "f" -> "f5", "g" -> "g0"|>, {}];
			m8 = commit[<|"a" -> "a0", "b" -> "b0", "c" -> "c0", "f" -> "f5\nf6\nf7\nf8", "g" -> "g0"|>, {m5}];
			m10 = commit[<|"a" -> "a0", "b" -> "b0", "c" -> "c0", "f" -> "f5\nf6\nf7\nf8", "g" -> "g10"|>, {m8}];
			a = commit[<|"a" -> "aA", "b" -> "b0", "c" -> "c0", "f" -> "f5", "g" -> "g0"|>, {m5}];
			b = commit[<|"a" -> "a0", "b" -> "bB", "c" -> "c0", "f" -> "f5\nf6\nf7\nf8", "g" -> "g0"|>, {m8}];
			merged = GitMerge[$Repo, {m10, a, b}, None];
			{files[merged], merged["Parents"] === {m10, a, b}}
		], "Bare" -> True]
	,
	{<|"a" -> "aA", "b" -> "bB", "c" -> "c0", "f" -> "f5\nf6\nf7\nf8", "g" -> "g10"|>, True}
	,
	TestID -> "commits-merges-OctopusThreeHeads"
]


VerificationTest[
	withRepo[
		Module[{m5, m8, m10, a, b, c, merged},
			m5 = commit[<|"a" -> "a0", "b" -> "b0", "c" -> "c0", "f" -> "f5", "g" -> "g0"|>, {}];
			m8 = commit[<|"a" -> "a0", "b" -> "b0", "c" -> "c0", "f" -> "f5\nf6\nf7\nf8", "g" -> "g0"|>, {m5}];
			m10 = commit[<|"a" -> "a0", "b" -> "b0", "c" -> "c0", "f" -> "f5\nf6\nf7\nf8", "g" -> "g10"|>, {m8}];
			a = commit[<|"a" -> "aA", "b" -> "b0", "c" -> "c0", "f" -> "f5", "g" -> "g0"|>, {m5}];
			b = commit[<|"a" -> "a0", "b" -> "bB", "c" -> "c0", "f" -> "f5\nf6\nf7\nf8", "g" -> "g0"|>, {m8}];
			c = commit[<|"a" -> "a0", "b" -> "b0", "c" -> "cC", "f" -> "f5", "g" -> "g0"|>, {m5}];
			merged = GitMerge[$Repo, {m10, b, a, c}, None];
			{files[merged], merged["Parents"] === {m10, b, a, c}}
		], "Bare" -> True]
	,
	{<|"a" -> "aA", "b" -> "bB", "c" -> "cC", "f" -> "f5\nf6\nf7\nf8", "g" -> "g10"|>, True}
	,
	TestID -> "commits-merges-OctopusFourHeads"
]


(* A head which is already merged (an ancestor of another head) is dropped, and doesn't revert anything. Duplicate heads
   are merged once. *)
VerificationTest[
	withRepo[
		Module[{m1, m2, m3, x, merged, deduplicated},
			m1 = commit[<|"b" -> "b0", "f" -> "f1", "g" -> "g0"|>, {}];
			m2 = commit[<|"b" -> "b0", "f" -> "f2", "g" -> "g0"|>, {m1}];
			m3 = commit[<|"b" -> "b0", "f" -> "f2", "g" -> "g3"|>, {m2}];
			x = commit[<|"b" -> "bX", "f" -> "f1", "g" -> "g0"|>, {m1}];
			merged = GitMerge[$Repo, {m3, m2, x}, None];
			deduplicated = GitMerge[$Repo, {m3, x, x}, None];
			{files[merged], merged["Parents"] === {m3, x}, deduplicated["Parents"] === {m3, x}, files[deduplicated] === files[merged]}
		], "Bare" -> True]
	,
	{<|"b" -> "bX", "f" -> "f2", "g" -> "g3"|>, True, True, True}
	,
	TestID -> "commits-merges-AlreadyMergedAndDuplicateHeads"
]


VerificationTest[
	withRepo[
		Module[{base, newer},
			base = commit[<|"a" -> "a0"|>, {}];
			newer = commit[<|"a" -> "a1"|>, {base}];
			{
				GitMerge[$Repo, {base, newer}, None] === newer,
				GitMerge[$Repo, {newer, base}, None] === newer,
				GitMerge[$Repo, {newer, newer}, None] === newer
			}
		], "Bare" -> True]
	,
	{True, True, True}
	,
	TestID -> "commits-merges-FastForward"
]


(* ::Subsection:: *)
(*Conflicts*)


(* A content conflict, and an add/add conflict, which has no ancestor *)
VerificationTest[
	withRepo[
		Module[{base, ours, theirs, result, conflicts, blob},
			blob[c_, name_] := GitFileBlob[$Repo, c, name];
			base = commit[<|"a" -> "a0"|>, {}];
			ours = commit[<|"a" -> "aO", "n" -> "nO"|>, {base}];
			theirs = commit[<|"a" -> "aT", "n" -> "nT"|>, {base}];
			result = quietConflictHandlers[GitMerge[$Repo, {ours, theirs}, None]];
			conflicts = SortBy[result[[2]]["Conflicts"], #["OurFileName"]&];
			{
				Head[result], result[[1]],
				conflicts === {
					<|"OurFileName" -> "a", "OurBlob" -> blob[ours, "a"], "TheirFileName" -> "a", "TheirBlob" -> blob[theirs, "a"],
						"AncestorFileName" -> "a", "AncestorBlob" -> blob[base, "a"]|>,
					<|"OurFileName" -> "n", "OurBlob" -> blob[ours, "n"], "TheirFileName" -> "n", "TheirBlob" -> blob[theirs, "n"],
						"AncestorFileName" -> None, "AncestorBlob" -> None|>
				}
			}
		], "Bare" -> True]
	,
	{Failure, "UnresolvedConflicts", True}
	,
	TestID -> "commits-merges-ConflictReport"
]


(* Modify/delete conflicts: the deleted side is missing *)
VerificationTest[
	withRepo[
		Module[{base, ours, theirs, result},
			base = commit[<|"a" -> "a0", "k" -> "k0"|>, {}];
			ours = commit[<|"a" -> "a1", "k" -> "k0"|>, {base}];
			theirs = commit[<|"k" -> "k1"|>, {base}];
			result = quietConflictHandlers[GitMerge[$Repo, {ours, theirs}, None]];
			{result[[1]], result[[2]]["Conflicts"][[All, {"OurFileName", "TheirFileName", "TheirBlob", "AncestorFileName"}]]}
		], "Bare" -> True]
	,
	{"UnresolvedConflicts", {<|"OurFileName" -> "a", "TheirFileName" -> None, "TheirBlob" -> None, "AncestorFileName" -> "a"|>}}
	,
	TestID -> "commits-merges-ModifyDeleteConflictReport"
]


VerificationTest[
	withRepo[
		Module[{base, ours, theirs},
			base = commit[<|"a" -> "a0", "k" -> "k0"|>, {}];
			ours = commit[<|"a" -> "a1", "k" -> "k0"|>, {base}];
			theirs = commit[<|"k" -> "k1"|>, {base}];
			files[GitMerge[$Repo, {ours, theirs}, None, "ConflictFunctions" -> <|"*" -> "ChooseOurs"|>]]
		], "Bare" -> True]
	,
	<|"a" -> "a1", "k" -> "k1"|>
	,
	TestID -> "commits-merges-ModifyDeleteResolvedWithOurs"
]


VerificationTest[
	withRepo[
		Module[{base, ours, theirs},
			base = commit[<|"a" -> "a0", "k" -> "k0"|>, {}];
			ours = commit[<|"k" -> "k1"|>, {base}];
			theirs = commit[<|"a" -> "a1", "k" -> "k0"|>, {base}];
			files[GitMerge[$Repo, {ours, theirs}, None, "ConflictFunctions" -> <|"*" -> "ChooseTheirs"|>]]
		], "Bare" -> True]
	,
	<|"a" -> "a1", "k" -> "k1"|>
	,
	TestID -> "commits-merges-ModifyDeleteResolvedWithTheirs"
]


(* Resolving one conflict must not disturb the others *)
VerificationTest[
	withRepo[
		Module[{base, ours, theirs},
			base = commit[<|"a" -> "a0", "b" -> "b0", "c" -> "c0", "d" -> "d0"|>, {}];
			ours = commit[<|"a" -> "aO", "b" -> "bO", "c" -> "c0", "d" -> "dO"|>, {base}];
			theirs = commit[<|"a" -> "aT", "b" -> "bT", "c" -> "cT", "d" -> "dT"|>, {base}];
			files[GitMerge[$Repo, {ours, theirs}, None, "ConflictFunctions" -> <|"*" -> "ChooseTheirs"|>]]
		], "Bare" -> True]
	,
	<|"a" -> "aT", "b" -> "bT", "c" -> "cT", "d" -> "dT"|>
	,
	TestID -> "commits-merges-SeveralResolvedConflicts"
]


(* A conflict function may open and close the repo being merged: GitClose used to free the repo while the merge was still
   using it, which crashed the kernel or read freed memory. *)
VerificationTest[
	withRepo[
		Module[{base, ours, theirs, resolve, merged},
			base = commit[<|"a" -> "a0", "b" -> "b0", "c" -> "c0"|>, {}];
			ours = commit[<|"a" -> "aO", "b" -> "bO", "c" -> "cO"|>, {base}];
			theirs = commit[<|"a" -> "aT", "b" -> "bT", "c" -> "cT"|>, {base}];
			resolve[conflict_] := Module[{r = GitOpen[$RepoDirectory], blob},
				blob = GitWriteBlob[conflict["Repo"], "resolved " <> conflict["OurFileName"]];
				GitClose[r];
				<|"Blob" -> blob, "FileName" -> conflict["OurFileName"]|>];
			merged = GitMerge[$Repo, {ours, theirs}, None, "ConflictFunctions" -> <|"*" -> resolve|>];
			{files[merged], merged["Parents"] === {ours, theirs}}
		], "Bare" -> True]
	,
	{<|"a" -> "resolved a", "b" -> "resolved b", "c" -> "resolved c"|>, True}
	,
	TestID -> "commits-merges-ConflictFunctionClosesRepo"
]


(* ::Subsection:: *)
(*MergeStrategy*)


(* Our side only changes whitespace, so with "IgnoreWhitespace" their change merges cleanly. *)
VerificationTest[
	withRepo[
		Module[{base, ours, theirs, merge},
			base = commit[<|"w" -> "line1\nline2\nline3\n"|>, {}];
			ours = commit[<|"w" -> "line1\nline2 \nline3\n"|>, {base}];
			theirs = commit[<|"w" -> "line1\nLINE2\nline3\n"|>, {base}];
			merge[strategy_] := Replace[quietConflictHandlers[GitMerge[$Repo, {ours, theirs}, None, "MergeStrategy" -> strategy]],
				{c_GitObject :> files[c]["w"], f_Failure :> f[[1]]}];
			merge /@ {{}, {"IgnoreWhitespace"}, "IgnoreWhitespace", {"Patience", "IgnoreWhitespace"}}
		], "Bare" -> True]
	,
	{"UnresolvedConflicts", "line1\nLINE2\nline3\n", "line1\nLINE2\nline3\n", "line1\nLINE2\nline3\n"}
	,
	TestID -> "commits-merges-MergeStrategy"
]


(* ::Subsection:: *)
(*Merges into the checked-out branch*)


VerificationTest[
	withRepo[
		Module[{c0, feature, c1, merged},
			writeFile["f.txt", "f0"]; writeFile["g.txt", "g0"];
			c0 = GitCommit[$Repo, "c0"];
			feature = GitCommit[$Repo, "feature", tree[<|"f.txt" -> "f1", "g.txt" -> "g0"|>], {GitSHA[c0]}];
			GitCreateBranch[$Repo, "feature", feature];
			writeFile["g.txt", "g1"];
			c1 = GitCommit[$Repo, "c1"];
			merged = GitMerge[$Repo, "feature"];
			{merged["Parents"] === {c1, feature}, ToGitObject[$Repo, "master"] === merged, readFile["f.txt"], readFile["g.txt"]}
		]]
	,
	{True, True, "f1", "g1"}
	,
	TestID -> "commits-merges-MergeIntoHeadBranch"
]


(* With "AllowCommit" -> False, the result goes to the index and the working tree, GitMerge returns the HEAD commit, and the
   merge is left in progress, so that the next commit is the merge commit. *)
VerificationTest[
	withRepo[
		Module[{c0, feature, c1, result, status, state, c2},
			writeFile["f.txt", "f0"]; writeFile["g.txt", "g0"];
			c0 = GitCommit[$Repo, "c0"];
			feature = GitCommit[$Repo, "feature", tree[<|"f.txt" -> "f1", "g.txt" -> "g0"|>], {GitSHA[c0]}];
			GitCreateBranch[$Repo, "feature", feature];
			writeFile["g.txt", "g1"];
			c1 = GitCommit[$Repo, "c1"];
			result = GitMerge[$Repo, "feature", "AllowCommit" -> False, "AllowFastForward" -> False];
			status = GitStatus[$Repo];
			state = GitProperties[$Repo, "State"];
			c2 = GitCommit[$Repo, "merged"];
			{result === c1, readFile["f.txt"], status["IndexModified"], status["Modified"], state,
				files[c2], c2["Parents"] === {c1, feature}, ToGitObject[$Repo, "master"] === c2, GitProperties[$Repo, "State"]}
		]]
	,
	{True, "f1", {"f.txt"}, {}, "Merge", <|"f.txt" -> "f1", "g.txt" -> "g1"|>, True, True, "None"}
	,
	TestID -> "commits-merges-AllowIndexChanges"
]


(* The merge commit has the parents that GitMerge would have given it: HEAD is dropped when it fast-forwards to a merged
   head, unless fast-forwards aren't allowed. *)
VerificationTest[
	withRepo[
		Module[{c0, a, b, c1, state, d, c2},
			writeFile["f.txt", "f0"]; writeFile["g.txt", "g0"];
			c0 = GitCommit[$Repo, "c0"];
			a = GitCommit[$Repo, "a", tree[<|"f.txt" -> "f1", "g.txt" -> "g0"|>], {GitSHA[c0]}];
			b = GitCommit[$Repo, "b", tree[<|"f.txt" -> "f0", "g.txt" -> "g1"|>], {GitSHA[c0]}];
			GitMerge[$Repo, {a, b}, "AllowCommit" -> False];
			c1 = GitCommit[$Repo, "c1"];
			state = GitProperties[$Repo, "State"];
			d = GitCommit[$Repo, "d", tree[<|"f.txt" -> "f1", "g.txt" -> "g1", "h.txt" -> "h1"|>], {GitSHA[c1]}];
			GitMerge[$Repo, d, "AllowCommit" -> False, "AllowFastForward" -> False];
			c2 = GitCommit[$Repo, "c2"];
			{c1["Parents"] === {a, b}, files[c1], state, c2["Parents"] === {c1, d}, files[c2], readFile["h.txt"],
				ToGitObject[$Repo, "master"] === c2, GitProperties[$Repo, "State"]}
		]]
	,
	{True, <|"f.txt" -> "f1", "g.txt" -> "g1"|>, "None", True, <|"f.txt" -> "f1", "g.txt" -> "g1", "h.txt" -> "h1"|>, "h1", True, "None"}
	,
	TestID -> "commits-merges-AllowIndexChangesParents"
]


VerificationTest[
	withRepo[
		Module[{c0, feature},
			writeFile["f.txt", "f0"];
			c0 = GitCommit[$Repo, "c0"];
			feature = GitCommit[$Repo, "feature", tree[<|"f.txt" -> "f1"|>], {GitSHA[c0]}];
			GitCreateBranch[$Repo, "feature", feature];
			GitCreateBranch[$Repo, "other", c0];
			Export[FileNameJoin[{$RepoDirectory, "f.txt"}], "local change", "Text"];
			{
				GitMerge[$Repo, "feature", "AllowCommit" -> False, "AllowFastForward" -> False],
				GitProperties[$Repo, "State"],
				GitMerge[$Repo, "feature", "other", "AllowCommit" -> False, "AllowFastForward" -> False],
				readFile["f.txt"],
				(* while a merge is in progress, another one isn't allowed *)
				Export[FileNameJoin[{$RepoDirectory, "f.txt"}], "f0", "Text"];
				Head[GitMerge[$Repo, "feature", "AllowCommit" -> False, "AllowFastForward" -> False]],
				GitMerge[$Repo, "feature", "AllowCommit" -> False, "AllowFastForward" -> False],
				GitProperties[$Repo, "State"]
			}
		]]
	,
	{Failure["WorkingTreeConflicts", <||>], "None", Failure["MergeNotAllowed", <||>], "local change", GitObject,
		Failure["MergeNotAllowed", <|"MessageTemplate" -> GitMerge::inprogress, "MessageParameters" -> {"Merge"}|>], "Merge"}
	,
	TestID -> "commits-merges-AllowIndexChangesFailures"
]


(* Like git, an index-only merge isn't done while the index has changes: the merge commit included them, and a staged file
   which the merge changes was overwritten if its working tree file was the one of HEAD. *)
VerificationTest[
	withRepo[
		Module[{c0, feature, merge, indexChanges},
			writeFile["f.txt", "f0"]; writeFile["s.txt", "s0"];
			c0 = GitCommit[$Repo, "c0"];
			feature = GitCommit[$Repo, "feature", tree[<|"f.txt" -> "f1", "s.txt" -> "s0"|>], {GitSHA[c0]}];
			GitCreateBranch[$Repo, "feature", feature];
			merge[] := GitMerge[$Repo, "feature", "AllowCommit" -> False, "AllowFastForward" -> False];
			indexChanges[] := Values[GitStatus[$Repo][[{"Modified", "IndexModified"}]]];
			{
				(* a staged change to another file *)
				writeFile["s.txt", "s-staged"];
				merge[],
				GitProperties[$Repo, "State"],
				FileExistsQ[FileNameJoin[{$Repo["GitDirectory"], "MERGE_HEAD"}]],
				indexChanges[],
				readFile["f.txt"],
				(* a staged change to the file the merge changes, whose working tree file is HEAD's *)
				GitReset[$Repo, "s.txt"];
				Export[FileNameJoin[{$RepoDirectory, "s.txt"}], "s0", "Text"];
				writeFile["f.txt", "f-staged"];
				Export[FileNameJoin[{$RepoDirectory, "f.txt"}], "f0", "Text"];
				merge[],
				indexChanges[],
				(* without them, the merge is done *)
				GitReset[$Repo, "f.txt"];
				merge[] === c0,
				GitProperties[$Repo, "State"],
				readFile["f.txt"]
			}
		]]
	,
	{
		Failure["IndexConflicts", <||>], "None", False, {{}, {"s.txt"}}, "f0",
		Failure["IndexConflicts", <||>], {{"f.txt"}, {"f.txt"}},
		True, "Merge", "f1"
	}
	,
	TestID -> "commits-merges-AllowIndexChangesStagedChanges"
]


(* An index-only merge is refused before the merge is done: the conflict functions ran first, for nothing. *)
VerificationTest[
	withRepo[
		Module[{c0, feature, c1, calls = 0, resolve, merge},
			writeFile["a.txt", "a0"]; writeFile["s.txt", "s0"];
			c0 = GitCommit[$Repo, "c0"];
			feature = GitCommit[$Repo, "feature", tree[<|"a.txt" -> "a-feature", "s.txt" -> "s0"|>], {GitSHA[c0]}];
			writeFile["a.txt", "a-master"];
			c1 = GitCommit[$Repo, "c1"];
			GitCreateBranch[$Repo, "other", c1];
			resolve[conflict_] := (calls++; <|"Blob" -> GitWriteBlob[conflict["Repo"], "resolved"], "FileName" -> conflict["OurFileName"]|>);
			merge[dest_] := GitMerge[$Repo, feature, dest, "AllowCommit" -> False, "ConflictFunctions" -> <|"a.txt" -> resolve|>];
			{
				writeFile["s.txt", "s-staged"];
				merge["HEAD"],
				merge["other"],
				calls,
				GitReset[$Repo, "s.txt"];
				merge["HEAD"] === c1,
				calls,
				readFile["a.txt"],
				GitProperties[$Repo, "State"]
			}
		]]
	,
	{Failure["IndexConflicts", <||>], Failure["MergeNotAllowed", <||>], 0, True, 1, "resolved", "Merge"}
	,
	TestID -> "commits-merges-AllowIndexChangesRefusedBeforeMerging"
]


(* A merge left in progress doesn't survive a checkout of another branch, as with git checkout: the next commit on that
   branch was made a merge of the old merge heads. *)
VerificationTest[
	withRepo[
		Module[{c0, feature, c1, c2, gitFile},
			gitFile[name_] := FileNameJoin[{$Repo["GitDirectory"], name}];
			writeFile["f.txt", "f0"];
			c0 = GitCommit[$Repo, "c0"];
			GitCreateBranch[$Repo, "third", c0];
			feature = GitCommit[$Repo, "feature", tree[<|"f.txt" -> "f0", "b.txt" -> "b1"|>], {GitSHA[c0]}];
			GitCreateBranch[$Repo, "feature", feature];
			writeFile["f.txt", "f1"];
			c1 = GitCommit[$Repo, "c1"];
			GitMerge[$Repo, "feature", "AllowCommit" -> False];
			{
				GitProperties[$Repo, "State"],
				(* abandon the merge, and switch branches *)
				GitReset[$Repo, "b.txt"];
				DeleteFile[FileNameJoin[{$RepoDirectory, "b.txt"}]];
				GitCheckoutReference[$Repo, "third"] === c0,
				GitProperties[$Repo, "State"],
				FileExistsQ /@ gitFile /@ {"MERGE_HEAD", "MERGE_MODE"},
				writeFile["t.txt", "t"];
				c2 = GitCommit[$Repo, "c2"];
				c2["Parents"] === {c0},
				files[c2]
			}
		]]
	,
	{"Merge", True, "None", {False, False}, True, <|"f.txt" -> "f0", "t.txt" -> "t"|>}
	,
	TestID -> "commits-merges-CheckoutEndsMerge"
]


(* The same for a checkout of a branch while HEAD is detached at its commit: the merge survived it. Detaching HEAD at the
   commit of the branch that is checked out, or checking out that branch, doesn't end the merge: GitMerge does the former
   to move the branch, after it has started the merge. *)
VerificationTest[
	withRepo[
		Module[{c0, feature, c1, c2, gitFile},
			gitFile[name_] := FileNameJoin[{$Repo["GitDirectory"], name}];
			writeFile["f.txt", "f0"];
			c0 = GitCommit[$Repo, "c0"];
			feature = GitCommit[$Repo, "feature", tree[<|"f.txt" -> "f0", "b.txt" -> "b1"|>], {GitSHA[c0]}];
			GitCreateBranch[$Repo, "feature", feature];
			writeFile["f.txt", "f1"];
			c1 = GitCommit[$Repo, "c1"];
			GitCreateBranch[$Repo, "third", c1];
			GitMerge[$Repo, "feature", "AllowCommit" -> False];
			{
				GitProperties[$Repo, "State"],
				GitCheckoutReference[$Repo, "master"] === c1,
				GitProperties[$Repo, "State"],
				(* abandon the merge, and switch branches *)
				GitReset[$Repo, "b.txt"];
				DeleteFile[FileNameJoin[{$RepoDirectory, "b.txt"}]];
				GitCheckoutReference[$Repo, GitSHA[c1]] === c1,
				GitProperties[$Repo, "State"],
				GitCheckoutReference[$Repo, "third"] === c1,
				GitProperties[$Repo, "HeadBranch"],
				GitProperties[$Repo, "State"],
				FileExistsQ /@ gitFile /@ {"MERGE_HEAD", "MERGE_MODE"},
				writeFile["t.txt", "t"];
				c2 = GitCommit[$Repo, "c2"];
				c2["Parents"] === {c1},
				files[c2]
			}
		]]
	,
	{"Merge", True, "Merge", True, "Merge", True, "third", "None", {False, False}, True, <|"f.txt" -> "f1", "t.txt" -> "t"|>}
	,
	TestID -> "commits-merges-CheckoutFromDetachedHeadEndsMerge"
]


(* While a merge is in progress, merging into the checked-out branch is refused, as git does (the checkout of the result
   dropped it), but merging into another branch isn't. A forced checkout of another branch ends the merge, too. *)
VerificationTest[
	withRepo[
		Module[{c0, a, b},
			writeFile["f.txt", "f0"]; writeFile["g.txt", "g0"];
			c0 = GitCommit[$Repo, "c0"];
			a = GitCommit[$Repo, "a", tree[<|"f.txt" -> "f1", "g.txt" -> "g0"|>], {GitSHA[c0]}];
			b = GitCommit[$Repo, "b", tree[<|"f.txt" -> "f0", "g.txt" -> "g1"|>], {GitSHA[c0]}];
			GitCreateBranch[$Repo, "other", c0];
			GitMerge[$Repo, a, "AllowCommit" -> False, "AllowFastForward" -> False];
			{
				GitProperties[$Repo, "State"],
				GitMerge[$Repo, b],
				GitMerge[$Repo, b, "other"] === b,
				ToGitObject[$Repo, "master"] === c0,
				GitProperties[$Repo, "State"],
				GitCheckoutReference[$Repo, "other", "Force" -> True];
				GitProperties[$Repo, "HeadBranch"],
				GitProperties[$Repo, "State"]
			}
		]]
	,
	{"Merge", Failure["MergeNotAllowed", <|"MessageTemplate" -> GitMerge::inprogress, "MessageParameters" -> {"Merge"}|>], True, True, "Merge", "other", "None"}
	,
	TestID -> "commits-merges-MergeDuringMerge"
]


(* Another operation in progress, like a cherry-pick, doesn't keep GitMerge from merging into the branch that is checked
   out: the checkout of the result ends it, as git checkout does. (Earlier versions of GitLink left CHERRY_PICK_HEAD behind
   after the commit of a cherry-pick, and GitMerge and GitPull then failed.) An index-only merge, whose commit would conclude
   both, is refused. *)
VerificationTest[
	withRepo[
		Module[{c0, feature, picked, gitFile},
			gitFile[name_] := FileNameJoin[{$Repo["GitDirectory"], name}];
			writeFile["f.txt", "f0"];
			c0 = GitCommit[$Repo, "c0"];
			feature = GitCommit[$Repo, "feature", tree[<|"f.txt" -> "f1"|>], {GitSHA[c0]}];
			picked = commit[<|"f.txt" -> "f0", "p.txt" -> "p"|>, {c0}];
			Export[gitFile["CHERRY_PICK_HEAD"], GitSHA[picked] <> "\n", "Text"];
			GitLink`Private`FlushRepoPropertiesCache[];
			{
				GitProperties[$Repo, "State"],
				GitMerge[$Repo, feature, "AllowCommit" -> False, "AllowFastForward" -> False],
				GitMerge[$Repo, feature] === feature,
				ToGitObject[$Repo, "master"] === feature,
				readFile["f.txt"],
				GitProperties[$Repo, "State"],
				FileExistsQ[gitFile["CHERRY_PICK_HEAD"]]
			}
		]]
	,
	{"CherryPick", Failure["MergeNotAllowed", <|"MessageTemplate" -> GitMerge::inprogress, "MessageParameters" -> {"CherryPick"}|>],
		True, True, "f1", "None", False}
	,
	TestID -> "commits-merges-MergeDuringCherryPick"
]


(* ::Subsection:: *)
(*GitMergeBase*)


(* With three or more commits, GitMergeBase gives a common ancestor of all of them (git merge-base --octopus). It gave the
   merge base of the first commit and a merge of the others (git merge-base A B C): b below, which isn't an ancestor of c. *)
VerificationTest[
	withRepo[
		Module[{a, b, c, d, other},
			a = commit[<|"f" -> "a"|>, {}];
			b = commit[<|"f" -> "b"|>, {a}];
			c = commit[<|"f" -> "c"|>, {a}];
			d = commit[<|"f" -> "d"|>, {b}];
			other = commit[<|"f" -> "other"|>, {}];
			{
				GitMergeBase[$Repo, d, b, c] === a,
				GitMergeBase[$Repo, d, b] === b,
				GitMergeBase[d, c] === a,
				GitMergeBase[$Repo, d, b, d] === b,
				GitMergeBase[$Repo, d, c, other],
				GitMergeBase[$Repo, d, other]
			}
		], "Bare" -> True]
	,
	{True, True, True, True, None, None}
	,
	TestID -> "commits-merges-MergeBaseOfThreeCommits"
]


(* ::Subsection:: *)
(*GitCherryPick*)


VerificationTest[
	withRepo[
		Module[{m0, m1, picked, result},
			m0 = commit[<|"a" -> "a0", "b" -> "b0"|>, {}];
			m1 = commit[<|"a" -> "a1", "b" -> "b0"|>, {m0}];
			picked = commit[<|"a" -> "a0", "b" -> "b0", "c" -> "c1"|>, {m0},
				"AuthorSignature" -> <|"Name" -> "Picker", "Email" -> "picker@example.com"|>];
			result = GitCherryPick[$Repo, picked, m1, "picked"];
			{files[result], result["Parents"] === {m1}, result["Author"]["Name"], ToGitObject[$Repo, "picked"] === result}
		], "Bare" -> True]
	,
	{<|"a" -> "a1", "b" -> "b0", "c" -> "c1"|>, True, "Picker", True}
	,
	TestID -> "commits-merges-CherryPick"
]


VerificationTest[
	withRepo[
		Module[{m0, m1, picked},
			m0 = commit[<|"a" -> "a0"|>, {}];
			m1 = commit[<|"a" -> "a1"|>, {m0}];
			picked = commit[<|"a" -> "aP"|>, {m0}];
			{GitCherryPick[$Repo, picked, m1, "None"], GitCherryPick[$Repo, m0, m1, "None"], GitCherryPick[$Repo, "nonexistent", m1, "None"]}
		], "Bare" -> True]
	,
	{$Failed, $Failed, $Failed}
	,
	{GitCherryPick::gitoperationfailed, GitCherryPick::invalidsource, GitCherryPick::badcommitish}
	,
	TestID -> "commits-merges-CherryPickFailures"
]


(* The checked-out branch can't be moved by GitCherryPick *)
VerificationTest[
	withRepo[
		Module[{m0, picked},
			writeFile["a", "a0"];
			m0 = GitCommit[$Repo, "m0"];
			picked = commit[<|"a" -> "a0", "c" -> "c1"|>, {m0}];
			{GitCherryPick[$Repo, picked, m0, "master"], ToGitObject[$Repo, "master"] === m0}
		]]
	,
	{$Failed, True}
	,
	{GitCherryPick::gitoperationfailed}
	,
	TestID -> "commits-merges-CherryPickCheckedOutBranch"
]


(* GitCherryPick[repo, commit, branch] applies the commit to the index and the working tree *)
VerificationTest[
	withRepo[
		Module[{m0, picked},
			writeFile["a", "a0"];
			m0 = GitCommit[$Repo, "m0"];
			picked = commit[<|"a" -> "a0", "c" -> "c1"|>, {m0}];
			{GitCherryPick[$Repo, picked, "master"], readFile["c"], GitStatus[$Repo]["IndexNew"], GitCherryPick[$Repo, "nonexistent", "master"]}
		]]
	,
	{True, "c1", {"c"}, False}
	,
	{GitCherryPick::badcommitish}
	,
	TestID -> "commits-merges-CherryPickIntoWorkingTree"
]


(* The commit of a cherry-pick ends it, as git commit does: CHERRY_PICK_HEAD and MERGE_MSG stayed, so that a later git commit
   took the author of the cherry-picked commit, and an index-only merge was refused. *)
VerificationTest[
	withRepo[
		Module[{m0, picked, feature, c1, gitFile},
			gitFile[name_] := FileNameJoin[{$Repo["GitDirectory"], name}];
			writeFile["a", "a0"];
			m0 = GitCommit[$Repo, "m0"];
			picked = commit[<|"a" -> "a0", "c" -> "c1"|>, {m0}, "AuthorSignature" -> <|"Name" -> "Picker", "Email" -> "picker@example.com"|>];
			feature = commit[<|"a" -> "a1"|>, {m0}];
			{
				GitCherryPick[$Repo, picked, "master"],
				GitProperties[$Repo, "State"],
				c1 = GitCommit[$Repo, "c1"];
				{files[c1], c1["Parents"] === {m0}},
				GitProperties[$Repo, "State"],
				FileExistsQ /@ gitFile /@ {"CHERRY_PICK_HEAD", "MERGE_MSG"},
				GitMerge[$Repo, feature, "AllowCommit" -> False] === c1
			}
		]]
	,
	{True, "CherryPick", {<|"a" -> "a0", "c" -> "c1"|>, True}, "None", {False, False}, True}
	,
	TestID -> "commits-merges-CommitEndsCherryPick"
]


(* Like git commit, a commit on HEAD also removes the files that git merge --squash leaves, though the repo isn't in a merge
   (SQUASH_MSG, and AUTO_MERGE): a later git commit started with the message of the squashed commits. A commit on another
   branch doesn't remove them. *)
VerificationTest[
	withRepo[
		Module[{c0, other, gitFile, stateFiles, c1},
			gitFile[name_] := FileNameJoin[{$Repo["GitDirectory"], name}];
			stateFiles[] := FileExistsQ /@ gitFile /@ {"SQUASH_MSG", "AUTO_MERGE"};
			writeFile["a", "a0"];
			c0 = GitCommit[$Repo, "c0"];
			other = commit[<|"a" -> "other"|>, {}];
			GitCreateBranch[$Repo, "other", other];
			writeFile["a", "a1"];
			Export[gitFile["SQUASH_MSG"], "Squashed commit of the following:\n", "Text"];
			Export[gitFile["AUTO_MERGE"], GitSHA[tree[<|"a" -> "a1"|>]] <> "\n", "Text"];
			GitLink`Private`FlushRepoPropertiesCache[];
			{
				GitProperties[$Repo, "State"],
				GitCommit[$Repo, "on other", tree[<|"a" -> "other 2"|>], {"other"}]["Parents"] === {other},
				stateFiles[],
				c1 = GitCommit[$Repo, "c1"];
				{c1["Parents"] === {c0}, files[c1]},
				stateFiles[]
			}
		]]
	,
	{"None", True, {True, True}, {True, <|"a" -> "a1"|>}, {False, False}}
	,
	TestID -> "commits-merges-CommitEndsSquash"
]


(* Only a commit which goes on HEAD ends a cherry-pick: not a commit on another branch at HEAD's commit (with the index's tree
   too, which detached HEAD onto the commit, and didn't move the branch), a commit with HEAD's SHA as its parent and another
   tree (which moves no branch), or a commit on HEAD whose checkout fails. They removed CHERRY_PICK_HEAD and MERGE_MSG, so
   that git cherry-pick --continue failed, and a later git commit didn't get the author of the picked commit. The files are
   restored after each commit, so that each one is checked by itself. *)
VerificationTest[
	withRepo[
		Module[{m0, picked, gitFile, saved, restore, state, other, side, onSHA, c1},
			gitFile[name_] := FileNameJoin[{$Repo["GitDirectory"], name}];
			restore[] := (KeyValueMap[Export[gitFile[#1], #2, "String"]&, saved]; GitLink`Private`FlushRepoPropertiesCache[]);
			state[] := (GitLink`Private`FlushRepoPropertiesCache[];
				{GitProperties[$Repo, "State"], FileExistsQ /@ gitFile /@ {"CHERRY_PICK_HEAD", "MERGE_MSG"}});
			writeFile["a", "a0"];
			m0 = GitCommit[$Repo, "m0"];
			GitCreateBranch[$Repo, "other", m0];
			GitCreateBranch[$Repo, "side", m0];
			picked = commit[<|"a" -> "a0", "c" -> "c1"|>, {m0}, "AuthorSignature" -> <|"Name" -> "Picker", "Email" -> "picker@example.com"|>];
			{
				GitCherryPick[$Repo, picked, "master"],
				saved = AssociationMap[ReadString[gitFile[#]]&, {"CHERRY_PICK_HEAD", "MERGE_MSG"}];
				state[],
				other = GitCommit[$Repo, "on other", tree[<|"a" -> "other"|>], {"other"}];
				{other["Parents"] === {m0}, ToGitObject[$Repo, "other"] === other, ToGitObject[$Repo, "HEAD"] === m0},
				state[],
				restore[];
				side = GitCommit[$Repo, "on side, with the index's tree", Automatic, {"side"}];
				{side["Parents"] === {m0}, files[side], ToGitObject[$Repo, "side"] === side, ToGitObject[$Repo, "HEAD"] === m0,
					GitProperties[$Repo, "HeadBranch"]},
				state[],
				restore[];
				onSHA = GitCommit[$Repo, "on HEAD's SHA", tree[<|"a" -> "sha"|>], {GitSHA[m0]}];
				{onSHA["Parents"] === {m0}, ToGitObject[$Repo, "HEAD"] === m0, GitProperties[$Repo, "HeadBranch"]},
				state[],
				restore[];
				(* the checkout would overwrite the file which the cherry-pick added *)
				GitCommit[$Repo, "checkout fails", tree[<|"a" -> "a0", "c" -> "c-other"|>], {"HEAD"}],
				{ToGitObject[$Repo, "HEAD"] === m0, readFile["c"]},
				state[],
				restore[];
				c1 = GitCommit[$Repo, "c1"];
				{files[c1], c1["Parents"] === {m0}, ToGitObject[$Repo, "master"] === c1},
				state[]
			}
		]]
	,
	{True, {"CherryPick", {True, True}}, {True, True, True}, {"CherryPick", {True, True}},
		{True, <|"a" -> "a0", "c" -> "c1"|>, True, True, "master"}, {"CherryPick", {True, True}}, {True, True, "master"},
		{"CherryPick", {True, True}}, $Failed, {True, "c1"}, {"CherryPick", {True, True}},
		{<|"a" -> "a0", "c" -> "c1"|>, True, True}, {"None", {False, False}}}
	,
	{GitCommit::checkoutconflict}
	,
	TestID -> "commits-merges-CommitOffHeadKeepsCherryPick"
]


(* The same for the files that git merge --squash leaves *)
VerificationTest[
	withRepo[
		Module[{c0, gitFile, restore, stateFiles, side, c1},
			gitFile[name_] := FileNameJoin[{$Repo["GitDirectory"], name}];
			restore[] := (
				Export[gitFile["SQUASH_MSG"], "Squashed commit of the following:\n", "Text"];
				Export[gitFile["AUTO_MERGE"], GitSHA[tree[<|"a" -> "a1"|>]] <> "\n", "Text"];
				GitLink`Private`FlushRepoPropertiesCache[]);
			stateFiles[] := FileExistsQ /@ gitFile /@ {"SQUASH_MSG", "AUTO_MERGE"};
			writeFile["a", "a0"];
			c0 = GitCommit[$Repo, "c0"];
			GitCreateBranch[$Repo, "other", c0];
			GitCreateBranch[$Repo, "side", c0];
			writeFile["a", "a1"];
			restore[];
			{
				GitCommit[$Repo, "on other", tree[<|"a" -> "other"|>], {"other"}]["Parents"] === {c0},
				stateFiles[],
				restore[];
				side = GitCommit[$Repo, "on side, with the index's tree", Automatic, {"side"}];
				{side["Parents"] === {c0}, ToGitObject[$Repo, "side"] === side, ToGitObject[$Repo, "HEAD"] === c0,
					GitProperties[$Repo, "HeadBranch"]},
				stateFiles[],
				restore[];
				GitCommit[$Repo, "on HEAD's SHA", tree[<|"a" -> "sha"|>], {GitSHA[c0]}]["Parents"] === {c0},
				stateFiles[],
				restore[];
				(* the checkout would overwrite the staged change *)
				GitCommit[$Repo, "checkout fails", tree[<|"a" -> "other"|>], {"HEAD"}],
				ToGitObject[$Repo, "HEAD"] === c0,
				stateFiles[],
				restore[];
				c1 = GitCommit[$Repo, "c1"];
				{c1["Parents"] === {c0}, files[c1]},
				stateFiles[]
			}
		]]
	,
	{True, {True, True}, {True, True, True, "master"}, {True, True}, True, {True, True}, $Failed, True, {True, True},
		{True, <|"a" -> "a1"|>}, {False, False}}
	,
	{GitCommit::checkoutconflict}
	,
	TestID -> "commits-merges-CommitOffHeadKeepsSquash"
]


(* Nor is a commit which doesn't go on HEAD the commit of a merge in progress: it has the parents it is given, and the merge
   stays. (A commit on another branch at HEAD's commit, also with the index's tree, or with HEAD's SHA as its parent, got the
   merged heads as parents, and ended the merge.) A commit on HEAD with a tree other than the index's still is. The files are
   restored after each commit, so that each one is checked by itself. *)
VerificationTest[
	withRepo[
		Module[{c0, feature, c1, gitFile, saved, restore, state, side, merge},
			gitFile[name_] := FileNameJoin[{$Repo["GitDirectory"], name}];
			restore[] := (KeyValueMap[Export[gitFile[#1], #2, "String"]&, saved]; GitLink`Private`FlushRepoPropertiesCache[]);
			state[] := (GitLink`Private`FlushRepoPropertiesCache[]; {GitProperties[$Repo, "State"], FileExistsQ[gitFile["MERGE_HEAD"]]});
			writeFile["f.txt", "f0"]; writeFile["g.txt", "g0"];
			c0 = GitCommit[$Repo, "c0"];
			feature = GitCommit[$Repo, "feature", tree[<|"f.txt" -> "f1", "g.txt" -> "g0"|>], {GitSHA[c0]}];
			GitCreateBranch[$Repo, "feature", feature];
			writeFile["g.txt", "g1"];
			c1 = GitCommit[$Repo, "c1"];
			GitCreateBranch[$Repo, "other", c1];
			GitCreateBranch[$Repo, "side", c1];
			GitMerge[$Repo, "feature", "AllowCommit" -> False, "AllowFastForward" -> False];
			saved = AssociationMap[ReadString[gitFile[#]]&, Select[{"MERGE_HEAD", "MERGE_MODE", "MERGE_MSG"}, FileExistsQ[gitFile[#]]&]];
			{
				state[],
				GitCommit[$Repo, "on other", tree[<|"f.txt" -> "other"|>], {"other"}]["Parents"] === {c1},
				state[],
				restore[];
				side = GitCommit[$Repo, "on side, with the index's tree", Automatic, {"side"}];
				{side["Parents"] === {c1}, files[side], ToGitObject[$Repo, "side"] === side, ToGitObject[$Repo, "HEAD"] === c1,
					GitProperties[$Repo, "HeadBranch"]},
				state[],
				restore[];
				GitCommit[$Repo, "on HEAD's SHA", tree[<|"f.txt" -> "sha"|>], {GitSHA[c1]}]["Parents"] === {c1},
				state[],
				restore[];
				(* a tree which keeps HEAD's f.txt, so that the checkout doesn't overwrite the merged one *)
				merge = GitCommit[$Repo, "merge", tree[<|"f.txt" -> "f0", "g.txt" -> "g1", "h.txt" -> "h"|>], {"HEAD"}];
				{merge["Parents"] === {c1, feature}, ToGitObject[$Repo, "master"] === merge, GitProperties[$Repo, "HeadBranch"],
					readFile["h.txt"]},
				state[]
			}
		]]
	,
	{{"Merge", True}, True, {"Merge", True}, {True, <|"f.txt" -> "f1", "g.txt" -> "g1"|>, True, True, "master"},
		{"Merge", True}, True, {"Merge", True}, {True, True, "master", "h"}, {"None", False}}
	,
	TestID -> "commits-merges-CommitOffHeadKeepsMerge"
]


(* The same with a detached HEAD, during a cherry-pick (with the files that git cherry-pick leaves): a commit on a branch at
   HEAD's commit with the index's tree moves that branch, rather than HEAD (and kept the cherry-pick then). A commit on HEAD
   whose checkout fails gives the commit, with the message of GitCheckoutReference, and HEAD stays. A commit with the index's
   tree on HEAD ends the cherry-pick, and HEAD stays detached. *)
VerificationTest[
	withRepo[
		Module[{c0, picked, gitFile, restore, state, onFeature, failed, c1},
			gitFile[name_] := FileNameJoin[{$Repo["GitDirectory"], name}];
			restore[] := (
				Export[gitFile["CHERRY_PICK_HEAD"], GitSHA[picked] <> "\n", "Text"];
				Export[gitFile["MERGE_MSG"], "picked\n", "Text"];
				GitLink`Private`FlushRepoPropertiesCache[]);
			state[] := (GitLink`Private`FlushRepoPropertiesCache[];
				{GitProperties[$Repo, "State"], FileExistsQ /@ gitFile /@ {"CHERRY_PICK_HEAD", "MERGE_MSG"}});
			writeFile["a", "a0"];
			c0 = GitCommit[$Repo, "c0"];
			GitCreateBranch[$Repo, "feature", c0];
			picked = commit[<|"a" -> "a0", "c" -> "c1"|>, {c0}];
			GitCheckoutReference[$Repo, GitSHA[c0]];
			writeFile["c", "c1"];
			restore[];
			{
				GitProperties[$Repo, "DetachedHeadQ"],
				state[],
				onFeature = GitCommit[$Repo, "on feature, with the index's tree", Automatic, {"feature"}];
				{onFeature["Parents"] === {c0}, files[onFeature], ToGitObject[$Repo, "feature"] === onFeature,
					ToGitObject[$Repo, "HEAD"] === c0, GitProperties[$Repo, "DetachedHeadQ"]},
				state[],
				restore[];
				(* the checkout would overwrite the file which the cherry-pick added *)
				failed = GitCommit[$Repo, "checkout fails", tree[<|"a" -> "a0", "c" -> "c-other"|>], {"HEAD"}];
				{failed["Parents"] === {c0}, ToGitObject[$Repo, "HEAD"] === c0, readFile["c"]},
				state[],
				restore[];
				c1 = GitCommit[$Repo, "c1"];
				{c1["Parents"] === {c0}, files[c1], ToGitObject[$Repo, "HEAD"] === c1, GitProperties[$Repo, "DetachedHeadQ"],
					ToGitObject[$Repo, "feature"] === onFeature, ToGitObject[$Repo, "master"] === c0},
				state[]
			}
		]]
	,
	{True, {"CherryPick", {True, True}}, {True, <|"a" -> "a0", "c" -> "c1"|>, True, True, True},
		{"CherryPick", {True, True}}, {True, True, "c1"}, {"CherryPick", {True, True}},
		{True, <|"a" -> "a0", "c" -> "c1"|>, True, True, True, True}, {"None", {False, False}}}
	,
	{GitCheckoutReference::checkoutconflict}
	,
	TestID -> "commits-merges-CommitOffDetachedHeadKeepsCherryPick"
]


(* ::Subsection:: *)
(*Commits and signatures*)


VerificationTest[
	withRepo[
		Module[{c1, c2},
			c1 = GitCommit[$Repo, "root", tree[<|"a" -> "a0"|>], None];
			c2 = GitCommit[$Repo, "root", tree[<|"a" -> "a1"|>], {}];
			{c1["Parents"], c2["Parents"], GitCommitQ[c1], GitCommitQ[c2]}
		], "Bare" -> True]
	,
	{{}, {}, True, True}
	,
	TestID -> "commits-merges-RootCommitParents"
]


(* A DateObject is read in its own time zone. The SHA of the commit pins down the times and offsets it stores. *)
VerificationTest[
	withRepo[
		Module[{t, c, raw},
			t = tree[<|"a" -> "a0"|>];
			c = GitCommit[$Repo, "commit", t, None,
				"AuthorSignature" -> <|"Name" -> "Author", "Email" -> "author@example.com",
					"TimeStamp" -> DateObject[{2020, 1, 1, 12, 0, 0}, TimeZone -> 5.5]|>,
				"CommitterSignature" -> <|"Name" -> "Committer", "Email" -> "committer@example.com",
					"TimeStamp" -> DateObject[{2021, 6, 30, 23, 59, 59.75}, TimeZone -> -3]|>];
			raw = StringJoin[
				"tree ", t[[1]], "\n",
				"author Author <author@example.com> ", ToString[UnixTime[DateObject[{2020, 1, 1, 6, 30, 0}, TimeZone -> 0]]], " +0530\n",
				"committer Committer <committer@example.com> ", ToString[UnixTime[DateObject[{2021, 7, 1, 2, 59, 59}, TimeZone -> 0]]], " -0300\n",
				"\n",
				"commit"];
			GitSHA[c] === commitSHA[raw]
		], "Bare" -> True]
	,
	True
	,
	TestID -> "commits-merges-SignatureTimeZone"
]


(* A signature read from a commit gives the same signature back. *)
VerificationTest[
	withRepo[
		Module[{author, committer, c1, c2},
			author = <|"Name" -> "Author", "Email" -> "author@example.com", "TimeStamp" -> DateObject[{2020, 1, 1, 12, 0, 0}, TimeZone -> 5.5]|>;
			committer = <|"Name" -> "Committer", "Email" -> "committer@example.com", "TimeStamp" -> DateObject[{2021, 6, 30, 23, 59, 59}, TimeZone -> -3]|>;
			c1 = commit[<|"a" -> "a0"|>, {}, "AuthorSignature" -> author, "CommitterSignature" -> committer];
			c2 = commit[<|"a" -> "a1"|>, {c1}, "AuthorSignature" -> c1["Author"], "CommitterSignature" -> c1["Committer"]];
			{
				UnixTime[c1["Author"]["TimeStamp"]] == UnixTime[author["TimeStamp"]], c1["Author"]["TimeStamp"]["TimeZone"] == 5.5,
				UnixTime[c1["Committer"]["TimeStamp"]] == UnixTime[committer["TimeStamp"]], c1["Committer"]["TimeStamp"]["TimeZone"] == -3,
				c2["Author"] === c1["Author"], c2["Committer"] === c1["Committer"]
			}
		], "Bare" -> True]
	,
	{True, True, True, True, True, True}
	,
	TestID -> "commits-merges-SignatureRoundTrip"
]


(* libgit2 writes the time of a signature as an unsigned 32-bit number, so other times are rejected rather than stored wrongly. *)
VerificationTest[
	withRepo[
		Module[{t, signature, commitAt, sha},
			t = tree[<|"a" -> "a0"|>];
			signature[date_] := <|"Name" -> "A", "Email" -> "a@example.com", "TimeStamp" -> date|>;
			commitAt[date_] := GitCommit[$Repo, "m", t, None, "AuthorSignature" -> signature[date], "CommitterSignature" -> signature[date]];
			sha[time_Integer, zone_String] := commitSHA[StringJoin[
				"tree ", t[[1]], "\n",
				"author A <a@example.com> ", ToString[time], " ", zone, "\n",
				"committer A <a@example.com> ", ToString[time], " ", zone, "\n",
				"\n",
				"m"]];
			{
				GitSHA[commitAt[DateObject[{1970, 1, 1, 0, 0, 0}, TimeZone -> 0]]] === sha[0, "+0000"],
				GitSHA[commitAt[DateObject[{2106, 2, 7, 6, 28, 15}, TimeZone -> 0]]] === sha[2^32 - 1, "+0000"],
				GitSHA[commitAt[DateObject[{2000, 2, 29, 13, 0, 0}, TimeZone -> 1]]] === sha[UnixTime[DateObject[{2000, 2, 29, 12, 0, 0}, TimeZone -> 0]], "+0100"],
				commitAt[DateObject[{1970, 1, 1, 1, 59, 59}, TimeZone -> 2]],
				commitAt[DateObject[{2106, 2, 7, 6, 28, 16}, TimeZone -> 0]]
			}
		], "Bare" -> True]
	,
	{True, True, True, $Failed, $Failed}
	,
	{GitCommit::badsignature, GitCommit::badsignature}
	,
	TestID -> "commits-merges-SignatureTimeRange"
]


(* A commit stores the time zone offset as +HHMM, and libgit2 only reads offsets of less than 15 hours back. Others are
   rejected: they made commits that git fsck rejects (e.g., +10000), or that were read back as +0000. *)
VerificationTest[
	withRepo[
		Module[{t, commitIn},
			t = tree[<|"a" -> "a0"|>];
			commitIn[zone_] := GitCommit[$Repo, "m", t, None, "AuthorSignature" ->
				<|"Name" -> "A", "Email" -> "a@example.com", "TimeStamp" -> DateObject[{2020, 1, 1, 0, 0, 0}, TimeZone -> zone]|>];
			{
				commitIn[14.75]["Author"]["TimeStamp"]["TimeZone"] == 14.75,
				commitIn[-12]["Author"]["TimeStamp"]["TimeZone"] == -12,
				commitIn[15],
				commitIn[-100]
			}
		], "Bare" -> True]
	,
	{True, True, $Failed, $Failed}
	,
	{GitCommit::badsignature, GitCommit::badsignature}
	,
	TestID -> "commits-merges-SignatureTimeZoneRange"
]


(* Without a TimeStamp, the signature has the current time. *)
VerificationTest[
	withRepo[
		Module[{c, start = UnixTime[]},
			c = commit[<|"a" -> "a0"|>, {}, "AuthorSignature" -> <|"Name" -> "j", "Email" -> "k"|>];
			{c["Author"]["Name"], c["Author"]["Email"], Abs[UnixTime[c["Author"]["TimeStamp"]] - start] <= 60}
		], "Bare" -> True]
	,
	{"j", "k", True}
	,
	TestID -> "commits-merges-SignatureWithoutTimeStamp"
]


(* Signatures given explicitly must be valid: they aren't replaced by the default identity. *)
VerificationTest[
	withRepo[
		Module[{t = tree[<|"a" -> "a0"|>]},
			{
				GitCommit[$Repo, "m", t, None, "AuthorSignature" -> <|"Name" -> "x"|>],
				GitCommit[$Repo, "m", t, None, "CommitterSignature" -> <||>]
			}
		], "Bare" -> True]
	,
	{$Failed, $Failed}
	,
	{GitCommit::badsignature, GitCommit::badsignature}
	,
	TestID -> "commits-merges-IncompleteSignatures"
]


VerificationTest[
	withRepo[
		Module[{t = tree[<|"a" -> "a0"|>]},
			{
				GitCommit[$Repo, "m", t, None, "CommitterSignature" -> <|"Name" -> "", "Email" -> "e"|>],
				GitCommit[$Repo, "m", t, None, "AuthorSignature" -> <|"Name" -> "j", "Email" -> "k", "TimeStamp" -> "yesterday"|>]
			}
		], "Bare" -> True]
	,
	{$Failed, $Failed}
	,
	{GitCommit::badsignature, GitCommit::badsignature}
	,
	TestID -> "commits-merges-InvalidSignatures"
]


(* GitSignature[repo, ref] gives the author, and GitSignature[repo] the identity configured for repo. *)
VerificationTest[
	withRepo[
		Module[{c},
			c = commit[<|"a" -> "a0"|>, {},
				"AuthorSignature" -> <|"Name" -> "Author", "Email" -> "author@example.com"|>,
				"CommitterSignature" -> <|"Name" -> "Committer", "Email" -> "committer@example.com"|>];
			{GitSignature[$Repo, GitSHA[c]]["Name"], c["Committer"]["Name"]}
		], "Bare" -> True]
	,
	{"Author", "Committer"}
	,
	TestID -> "commits-merges-GitSignatureOfCommit"
]


VerificationTest[
	withRepo[
		Module[{config = FileNameJoin[{$RepoDirectory, ".git", "config"}], stream, c},
			GitClose[$Repo];
			stream = OpenAppend[config];
			WriteString[stream, "[user]\n\tname = Repo User\n\temail = repo-user@example.com\n"];
			Close[stream];
			$Repo = GitOpen[$RepoDirectory];
			c = GitCommit[$Repo, "m", tree[<|"a" -> "a0"|>], None];
			{GitSignature[$Repo][[{"Name", "Email"}]], c["Author"]["Name"], c["Committer"]["Name"]}
		]]
	,
	{<|"Name" -> "Repo User", "Email" -> "repo-user@example.com"|>, "Repo User", "Repo User"}
	,
	TestID -> "commits-merges-GitSignatureOfRepo"
]


Quiet[DeleteDirectory[$MergeTestRoot, DeleteContents->True]];


EndTestSection[]
