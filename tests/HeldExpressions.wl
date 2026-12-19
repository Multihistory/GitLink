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
			"?(*c*)\"*)\nGitLinkTestCtx3\\!Bad`x\n?(*c*)\"*)\n",
			"?(*c*) \"\nGitLinkTestCtx4\\!Bad`x\n?(*c*) \"\n",
			"f[\\\\!x]",
			"\\\" \\!x \"",
			"(* c *)?\"\n<< \\!x\n(* c *)?\"\n",
			"?abc?\"\n<< \\!x\n?abc?\"\n",
			"a ?" <> StringRepeat["\\\n    ", 12] <> "x;\n<< \\!x\n",
			"f[x_?\"a\"] := \"\\!\\(x\\)\""};
		results = refused /@ cases;
		GitClose[repo];
		{results,
			Contexts["GitLinkTestCtx*"],
			Select[Names["Global`*"], StringContainsQ[#, fdd0]&],
			Select[Names["System`*"], StringContainsQ[#, fdd0]&]}
	],
	{ConstantArray["linearsyntax", 25], {}, {}, {}},
	TestID -> "held-expressions-refuses-linear-syntax-outside-strings"
]


(* ::Text:: *)
(*Exotic prefix ? Information forms (such as ?;" or ?1") combined with \! are also refused without evaluating any code.*)


VerificationTest[
	Module[{repo = GitInit[heldTestPath["linear-syntax-exotic-info"]], refused, rLine, rEval},
		ClearAll[Global`heldExoticInfoHit];
		refused = Quiet[Check[
			GitReadBlob[GitWriteBlob[repo, #], "HeldExpressions"],
			"linearsyntax", GitReadBlob::linearsyntax], GitReadBlob::linearsyntax]&;
		rLine = refused /@ {
			"?;\"\n<< \\!x\n?;\"\n",
			"?1\"\n<< \\!x\n?1\"\n"};
		rEval = Quiet[GitReadBlob[GitWriteBlob[repo, #], "HeldExpressions"]]& /@ {
			"?;\"\n\\!\\(\\*RowBox[{Global`heldExoticInfoHit = 1; \"x\"}]\\)\n?;\"\n",
			"?1\"\n\\!\\(\\*RowBox[{Global`heldExoticInfoHit = 2; \"x\"}]\\)\n?1\"\n"};
		GitClose[repo];
		{rLine, rEval, ValueQ[Global`heldExoticInfoHit]}
	],
	{{"linearsyntax", "linearsyntax"}, {$Failed, $Failed}, False},
	TestID -> "held-expressions-refuses-exotic-information-forms-without-evaluation"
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
			read["f[x_?(*c*)\n NumericQ] := \"\\!\\(x\\)\""],
			read["f[x_?NumericQ] := \"\\!\\(x\\)\""],
			read["(* ?(* *) *) \"a \\! b\""],
			read["\"abc?\\\"def\" + \"a \\! b\""],
			read["(* \\\" *) \"a \\! b\""]};
		GitClose[repo];
		result
	],
	{
		{HoldComplete[1]},
		{HoldComplete[1]},
		{HoldComplete[1]},
		{HoldComplete[1]},
		{HoldComplete[f["What?", "a \! b", "\\!", "a\\\n", "b \! c"]]},
		{HoldComplete[f[x_?NumericQ] := "\!\(x\)"]},
		{HoldComplete[f[x_?NumericQ] := "\!\(x\)"]},
		{HoldComplete[f[x_?NumericQ] := "\!\(x\)"]},
		{HoldComplete["a \! b"]},
		{HoldComplete["abc?\"def" + "a \! b"]},
		{HoldComplete["a \! b"]}},
	TestID -> "held-expressions-allows-linear-syntax-in-strings-and-comments"
]


(* ::Text:: *)
(*Scanning a single line containing tens of thousands of question-comment-opener tokens along with \! stays linear time on both the fast path and the fallback token scanner.*)


VerificationTest[
	Module[{repo = GitInit[heldTestPath["linear-time-scan"]], body, sFast, sFallback, sQuestions,
			fastMatched, fallbackBypassed, questionsBypassed, t1, r1, t2, r2, t3, r3},
		body = "{" <> StringRiffle[ConstantArray["\"?(*\"", 40000], ","] <> ", \"\\!\\(x\\)\"}";
		sFast = body;
		(* Prepending a nested comment bypasses $linearSyntaxFastSafe and exercises $linearSyntaxScanToken directly. *)
		sFallback = "(* (* *) *) " <> body;
		sQuestions = "(* (* *) *) \"" <> StringRepeat["?", 40000] <> "\\!\\(x\\)\"";
		fastMatched = TrueQ[StringMatchQ[sFast, GitLink`Private`$linearSyntaxFastSafe]];
		fallbackBypassed = !TrueQ[StringMatchQ[sFallback, GitLink`Private`$linearSyntaxFastSafe]];
		questionsBypassed = !TrueQ[StringMatchQ[sQuestions, GitLink`Private`$linearSyntaxFastSafe]];
		{t1, r1} = AbsoluteTiming[GitReadBlob[GitWriteBlob[repo, sFast], "HeldExpressions"]];
		{t2, r2} = AbsoluteTiming[GitReadBlob[GitWriteBlob[repo, sFallback], "HeldExpressions"]];
		{t3, r3} = AbsoluteTiming[GitReadBlob[GitWriteBlob[repo, sQuestions], "HeldExpressions"]];
		GitClose[repo];
		{fastMatched, fallbackBypassed, questionsBypassed, MatchQ[r1, {HoldComplete[_List]}],
			MatchQ[r2, {HoldComplete[_List]}], MatchQ[r3, {HoldComplete[_String]}], t1 < 3, t2 < 3, t3 < 3}
	],
	{True, True, True, True, True, True, True, True, True},
	TestID -> "held-expressions-linear-time-on-many-question-comments"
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
	Module[{repo = GitInit[heldTestPath["choose-both-empty-args"]], base, ours, theirs, merged, text, called = False},
		base = heldTestCommit[repo, <|"a.m" -> "Global`heldEmptyHead[1, 2]"|>, {}, "base"];
		ours = heldTestCommit[repo, <|"a.m" -> "Global`heldEmptyHead[2]"|>, {base}, "ours"];
		theirs = heldTestCommit[repo, <|"a.m" -> "Global`heldEmptyHead[1]"|>, {base}, "theirs"];
		merged = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge",
			"ConflictFunctions" -> <|"a.m" -> Function[c, called = True; GitLink`Private`conflictHandler[c, "ChooseBothArguments"]]|>];
		text = If[MatchQ[merged, _GitObject], GitReadBlob[GitFileBlob[repo, merged, "a.m"]], merged];
		GitClose[repo];
		{called, ToExpression[text, InputForm, HoldComplete] === HoldComplete[Global`heldEmptyHead[]]}
	],
	{True, True},
	TestID -> "choose-both-arguments-empty-arguments"
]


VerificationTest[
	Module[{repo = GitInit[heldTestPath["choose-both-indeterminate-msg"]], base, ours, theirs, merged, msgArgs = None},
		base = heldTestCommit[repo, <|"a.m" -> "f[1]"|>, {}, "base"];
		ours = heldTestCommit[repo, <|"a.m" -> "f[2]\nf[3]"|>, {base}, "ours"];
		theirs = heldTestCommit[repo, <|"a.m" -> "f[4]"|>, {base}, "theirs"];
		Internal`InheritedBlock[{Message},
			Unprotect[Message];
			Message[GitLink`Private`handleConflicts::incompatexprs, arg_] := (msgArgs = ToString[arg]; Null);
			merged = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge",
				"ConflictFunctions" -> <|"a.m" -> "ChooseBothArguments"|>];
		];
		GitClose[repo];
		{Head[merged], msgArgs}
	],
	{Failure, "f,Indeterminate,f"},
	TestID -> "choose-both-arguments-incompatexprs-shows-indeterminate"
]


Scan[GitClose, Cases[GitRepos[], (path_String -> repo_GitRepo) /; StringStartsQ[path, $HeldTestDirectory] :> repo]];
DeleteDirectory[$HeldTestDirectory, DeleteContents -> True];


EndTestSection[]
