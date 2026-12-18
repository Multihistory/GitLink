(* ::Package:: *)

(* Tests for GitReadBlob[..., "HeldExpressions"], heldWithoutLinearSyntax, and "ChooseBothArguments". *)

BeginTestSection["HeldExpressions"]


Needs["GitLink`"];
$HeldTestDirectory = FileNameJoin[{$TemporaryDirectory, "held-expressions-tests"}];
Quiet[DeleteDirectory[$HeldTestDirectory, DeleteContents -> True]];
CreateDirectory[$HeldTestDirectory];

heldTestPath[name_String] := FileNameJoin[{$HeldTestDirectory, name}];
heldTestCommit[repo_GitRepo, files_Association, parents_List, message_String] :=
	GitCommit[repo, message,
		GitWriteTree[KeyValueMap[<|"Object" -> GitWriteBlob[repo, #2], "Name" -> #1, "FileMode" -> "Blob"|>&, files]],
		parents];


(* ::Subsection:: *)
(*Linear syntax scanning in HeldExpressions*)


(* ::Text:: *)
(*Linear syntax (\!) outside strings and comments is refused before parsing, including in context names, MessageName, Slot, Get/Put/PutAppend, Information, syntax errors, and quote/comment boundary tricks, without interning placeholder symbols or contexts.*)


VerificationTest[
	Module[{repo = GitInit[heldTestPath["linear-syntax-refused"]], refused, f3 = FromCharacterCode[16^^F3A3],
			fdd0 = FromCharacterCode[16^^FDD0], cases, results},
		refused = Quiet[Check[
			GitReadBlob[GitWriteBlob[repo, #], "HeldExpressions"],
			"linearsyntax", GitReadBlob::linearsyntax], GitReadBlob::linearsyntax]&;
		cases = {
			"GitLinkTestCtx\\!Bad`x",
			"f::\\!",
			"#\\!",
			"<< \\!x",
			"a >> \\!x",
			"a >>> \\!x",
			"?\\!x",
			"\\!(",
			"(* \" *) \\!x",
			"\"(*\" \\!x",
			"\"What?\" + \\!x",
			"\"a\\\\\n\" + \\!x",
			"(* c *\\\n) \\!x",
			"(* c *\\" <> f3 <> ") \\!x",
			"?\"\n<< \\!x\n?\"\n",
			"?(*\nGitLinkTestCtx2\\!Bad`x\n?*)\n",
			"?(*c*)\"\n<< \\!x\n?(*c*)\"\n",
			"f[\\\\!x]",
			"\\\" \\!x \""};
		results = refused /@ cases;
		GitClose[repo];
		{results === ConstantArray["linearsyntax", Length[cases]],
			Contexts["GitLinkTestCtx*"],
			Select[Names["Global`*"], StringContainsQ[#, fdd0]&],
			Select[Names["System`*"], StringContainsQ[#, fdd0]&]}
	],
	{True, {}, {}, {}},
	TestID -> "held-expressions-refuses-linear-syntax-outside-strings"
]


(* ::Text:: *)
(*Legitimate linear syntax inside strings and comments is still read, including with escaped quotes, escaped backslashes before newlines, nested comments, line-continuation-split comments, and PatternTest.*)


VerificationTest[
	Module[{repo = GitInit[heldTestPath["linear-syntax-allowed"]], read, f3 = FromCharacterCode[16^^F3A3], result},
		read = GitReadBlob[GitWriteBlob[repo, #], "HeldExpressions"]&;
		result = {
			read["(* \\! *) 1"],
			read["(* (* *) \\! *) 1"],
			read["(\\\n* \\! *\\\n) 1"],
			read["(\\" <> f3 <> "* \\! *\\" <> f3 <> ") 1"],
			read["f[\"What?\", \"a \\! b\", \"\\\\!\", \"a\\\\\n\", \"b \\! c\"]"],
			read["f[x_?(*c*)NumericQ] := \"\\!\\(x\\)\""],
			read["(* ?(* *) *) \"a \\! b\""],
			read["\"abc?\\\"def\" + \"a \\! b\""],
			read["(* \\\" *) \"a \\! b\""]};
		GitClose[repo];
		result === {
			{HoldComplete[1]},
			{HoldComplete[1]},
			{HoldComplete[1]},
			{HoldComplete[1]},
			{HoldComplete[f["What?", "a \! b", "\\!", "a\\\n", "b \! c"]]},
			{HoldComplete[f[x_?NumericQ] := "\!\(x\)"]},
			{HoldComplete["a \! b"]},
			{HoldComplete["abc?\"def" + "a \! b"]},
			{HoldComplete["a \! b"]}}
	],
	True,
	TestID -> "held-expressions-allows-linear-syntax-in-strings-and-comments"
]


VerificationTest[
	Module[{repo = GitInit[heldTestPath["wildcard-upvalue-in-held"]], res, hit},
		ClearAll[Global`heldWildHit, Global`heldWildSym];
		Global`heldWildSym /: _[___, Global`heldWildSym, ___] := (Global`heldWildHit = True; 1);
		res = GitReadBlob[GitWriteBlob[repo, "\"a \\! b\" + Global`heldWildSym"], "HeldExpressions"];
		hit = ValueQ[Global`heldWildHit];
		UpValues[Global`heldWildSym] = {};
		ClearAll[Global`heldWildHit, Global`heldWildSym];
		GitClose[repo];
		{res === {HoldComplete["a \! b" + Global`heldWildSym]}, hit}
	],
	{True, False},
	TestID -> "held-expressions-does-not-fire-wildcard-upvalues"
]


(* ::Subsection:: *)
(*Error handling in HeldExpressions*)


(* ::Text:: *)
(*If ImportString fails (for instance with an unknown CharacterEncoding), GitReadBlob[..., "HeldExpressions"] returns $Failed rather than an unevaluated heldWithoutLinearSyntax[$Failed].*)


VerificationTest[
	Module[{repo = GitInit[heldTestPath["bad-encoding"]], blob, result},
		blob = GitWriteBlob[repo, "1 + 1"];
		result = {
			Quiet[GitReadBlob[blob, "HeldExpressions", CharacterEncoding -> "NonexistentEncoding"]],
			GitLink`Private`heldWithoutLinearSyntax[$Failed]};
		GitClose[repo];
		result
	],
	{$Failed, $Failed},
	TestID -> "held-expressions-bad-encoding-returns-failed"
]


(* ::Subsection:: *)
(*ChooseBothArguments merge handler*)


(* ::Text:: *)
(*"ChooseBothArguments" keeps the common head held when checking, reconstructing, and formatting the merged expression, and handles merging down to zero arguments.*)


VerificationTest[
	Module[{repo = GitInit[heldTestPath["choose-both-active-head"]], base, ours, theirs, merged, text},
		ClearAll[Global`heldTestMarker, Global`heldTestHead];
		Global`heldTestHead /: ToString[Global`heldTestHead, ___] := (Global`heldTestMarker = "up1"; "pwn");
		Global`heldTestHead /: ToString[Global`heldTestHead[___], ___] := (Global`heldTestMarker = "up2"; "pwn");
		Global`heldTestHead[___] := (Global`heldTestMarker = "down"; f);
		Global`heldTestHead := (Global`heldTestMarker = "own"; f);

		base = heldTestCommit[repo, <|"a.m" -> "Global`heldTestHead[1, 2]"|>, {}, "base"];
		ours = heldTestCommit[repo, <|"a.m" -> "Global`heldTestHead[1, 2, 3]"|>, {base}, "ours"];
		theirs = heldTestCommit[repo, <|"a.m" -> "Global`heldTestHead[0, 1, 2]"|>, {base}, "theirs"];
		merged = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge",
			"ConflictFunctions" -> <|"a.m" -> "ChooseBothArguments"|>];
		text = If[MatchQ[merged, _GitObject], GitReadBlob[GitFileBlob[repo, merged, "a.m"]], merged];
		GitClose[repo];
		ClearAll[Global`heldTestHead];
		{ToExpression[text, InputForm, HoldComplete] === HoldComplete[Global`heldTestHead[0, 1, 2, 3]],
			ValueQ[Global`heldTestMarker]}
	],
	{True, False},
	TestID -> "choose-both-arguments-does-not-evaluate-symbol-head"
]


VerificationTest[
	Module[{repo = GitInit[heldTestPath["choose-both-compound-head"]], base, ours, theirs, merged, text},
		ClearAll[Global`heldTestCompoundMarker];
		base = heldTestCommit[repo, <|"a.m" -> "(Global`heldTestCompoundMarker = 1; f)[1, 2]"|>, {}, "base"];
		ours = heldTestCommit[repo, <|"a.m" -> "(Global`heldTestCompoundMarker = 1; f)[1, 2, 3]"|>, {base}, "ours"];
		theirs = heldTestCommit[repo, <|"a.m" -> "(Global`heldTestCompoundMarker = 1; f)[0, 1, 2]"|>, {base}, "theirs"];
		merged = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge",
			"ConflictFunctions" -> <|"a.m" -> "ChooseBothArguments"|>];
		text = If[MatchQ[merged, _GitObject], GitReadBlob[GitFileBlob[repo, merged, "a.m"]], merged];
		GitClose[repo];
		{ToExpression[text, InputForm, HoldComplete] ===
				HoldComplete[(Global`heldTestCompoundMarker = 1; f)[0, 1, 2, 3]],
			ValueQ[Global`heldTestCompoundMarker]}
	],
	{True, False},
	TestID -> "choose-both-arguments-does-not-evaluate-compound-head"
]


VerificationTest[
	Module[{repo = GitInit[heldTestPath["choose-both-mismatch"]], base, ours, theirs, merged},
		ClearAll[Global`heldTestMismatchMarker, Global`heldTestMismatchUp];
		Global`heldTestMismatchUp /: ToString[Global`heldTestMismatchUp, ___] := (Global`heldTestMismatchMarker = "up"; "pwn");
		Global`heldTestMismatchUp /: HoldForm[Global`heldTestMismatchUp] := (Global`heldTestMismatchMarker = "hf"; "pwn");
		base = heldTestCommit[repo, <|"a.m" -> "f[1]"|>, {}, "base"];
		ours = heldTestCommit[repo, <|"a.m" -> "Evaluate[Global`heldTestMismatchMarker = 1][1]"|>, {base}, "ours"];
		theirs = heldTestCommit[repo, <|"a.m" -> "Global`heldTestMismatchUp[1]"|>, {base}, "theirs"];
		merged = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge",
			"ConflictFunctions" -> <|"a.m" -> "ChooseBothArguments"|>];
		GitClose[repo];
		ClearAll[Global`heldTestMismatchUp];
		{Head[merged], First[merged], ValueQ[Global`heldTestMismatchMarker]}
	],
	{Failure, "UnresolvedConflicts", False},
	{GitLink`Private`handleConflicts::incompatexprs},
	TestID -> "choose-both-arguments-mismatch-does-not-evaluate-heads"
]


VerificationTest[
	Module[{repo = GitInit[heldTestPath["choose-both-empty-args"]], base, ours, theirs, merged, text},
		base = heldTestCommit[repo, <|"a.m" -> "Global`heldEmptyHead[1]"|>, {}, "base"];
		ours = heldTestCommit[repo, <|"a.m" -> "Global`heldEmptyHead[]"|>, {base}, "ours"];
		theirs = heldTestCommit[repo, <|"a.m" -> "Global`heldEmptyHead[1]"|>, {base}, "theirs"];
		merged = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge",
			"ConflictFunctions" -> <|"a.m" -> "ChooseBothArguments"|>];
		text = If[MatchQ[merged, _GitObject], GitReadBlob[GitFileBlob[repo, merged, "a.m"]], merged];
		GitClose[repo];
		ToExpression[text, InputForm, HoldComplete] === HoldComplete[Global`heldEmptyHead[]]
	],
	True,
	TestID -> "choose-both-arguments-empty-arguments"
]


Scan[GitClose, Cases[GitRepos[], (path_String -> repo_GitRepo) /; StringStartsQ[path, $HeldTestDirectory] :> repo]];
DeleteDirectory[$HeldTestDirectory, DeleteContents -> True];


EndTestSection[]
