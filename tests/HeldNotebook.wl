(* ::Package:: *)

(* Tests for HoldComplete-based StandardNotebookMerge, heldNotebook, symbol cleanup, and signed notebook detection. *)

BeginTestSection["HeldNotebook"]


Needs["GitLink`"];
$HeldNbTestDirectory = FileNameJoin[{$TemporaryDirectory, "held-notebook-tests"}];
Quiet[DeleteDirectory[$HeldNbTestDirectory, DeleteContents -> True]];
CreateDirectory[$HeldNbTestDirectory];

heldNbTestPath[name_String] := FileNameJoin[{$HeldNbTestDirectory, name}];
heldNbTestCommit[repo_GitRepo, files_Association, parents_List, message_String] :=
	GitCommit[repo, message,
		GitWriteTree[KeyValueMap[<|"Object" -> GitWriteBlob[repo, #2], "Name" -> #1, "FileMode" -> "Blob"|>&, files]],
		parents];

(* Mocks FrontEnd`NotebookToString without evaluating the held notebook or group states. *)
$lastCapturedGroups = "";
SetAttributes[withHeldFEMock, HoldAllComplete];
withHeldFEMock[expr_] :=
	Block[{UsingFrontEnd = Identity,
			MathLink`CallFrontEnd = Function[req,
				Replace[HoldComplete[req],
					HoldComplete[Verbatim[Unevaluated][FrontEnd`NotebookToString[nb_, groups_]] | FrontEnd`NotebookToString[nb_, groups_]] :> (
						$lastCapturedGroups = ToString[Unevaluated[groups], InputForm];
						ToString[Unevaluated[nb], InputForm]
					)],
				HoldAllComplete]},
		expr
	];


(* ::Subsection:: *)
(*Code in any notebook position merges without evaluation*)


(* ::Text:: *)
(*Because StandardNotebookMerge keeps notebooks in HoldComplete through parsing, diffing, and serialization, marker code in cell contents, cell options, notebook options, option names, Dynamic group states, CompressedData, Evaluate/Unevaluated/Sequence, and symbols with OwnValues or wildcard UpValues merges cleanly, stays preserved in the merged output, and never evaluates.*)


VerificationTest[
	Module[{repo = GitInit[heldNbTestPath["markers-all-positions"]], compCode, baseNb, oursNb, theirsNb,
			base, ours, theirs, merged, mergedText, mergedGroups, bogusGroupTheirs, bogusGroupRes, hit},
		ClearAll["Global`heldNbHit", "Global`heldNbWild", "Global`heldNbOwn"];
		compCode = Compress[Unevaluated[Global`heldNbHit = "compressed"]];
		Global`heldNbWild /: _[___, Global`heldNbWild, ___] := (Global`heldNbHit = "wild"; "BAD");
		Global`heldNbOwn := (Global`heldNbHit = "own"; "BAD");

		baseNb = StringJoin[
			"Notebook[{",
			"Cell[CellGroupData[{",
			"Cell[\"base-ours\", \"Text\"],",
			"Cell[\"base-theirs\", \"Text\"]",
			"}, Dynamic[Global`heldNbHit = \"group-dyn\"]]]",
			"}, Background -> White, WindowTitle -> \"base\"]"];
		oursNb = StringReplace[baseNb, "\"base-ours\"" -> "\"edited-ours\""];
		theirsNb = StringJoin[
			"Notebook[{",
			"Cell[CellGroupData[{",
			"Cell[\"base-ours\", \"Text\"],",
			"Cell[Global`heldNbHit = \"cell-body\"; \"edited-theirs\", \"Text\", ",
				"CellTags -> (Global`heldNbHit = \"cell-opt-val\"), ",
				"(Global`heldNbHit = \"cell-opt-name\") -> 1, ",
				"Global`heldNbWild -> 2],",
			"Cell[Evaluate[Global`heldNbHit = \"eval\"], \"Text\"],",
			"Cell[Unevaluated[Global`heldNbHit = \"uneval\"], \"Text\"],",
			"Cell[Sequence[Evaluate[Global`heldNbHit = \"seq-eval\"]], \"Text\"],",
			"Cell[BoxData[Global`heldNbWild], \"Output\"],",
			"Cell[BoxData[Global`heldNbOwn], \"Output\"],",
			"Cell[BoxData[CompressedData[\"", compCode, "\"]], \"Output\"]",
			"}, Dynamic[Global`heldNbHit = \"group-dyn\"]]]",
			"}, Background -> White, WindowTitle -> \"base\", ",
			"TaggingRules -> (Global`heldNbHit = \"nb-opt-val\"), ",
			"(Global`heldNbHit = \"nb-opt-name\") -> 3, ",
			"Global`heldNbWild -> 4, ",
			"CharacterEncoding -> (Global`heldNbHit = \"char-enc\"), ",
			"StyleDefinitions -> Notebook[{Global`heldNbHit = \"style-cell\"}, WindowSize -> {100, 100}, Background -> White], ",
			"ScrollingOptions -> {\"VerticalScrollRange\" -> Fit}, ",
			"ScrollingOptions -> {(Global`heldNbHit = \"scroll-sub\") -> 5}]"];
		bogusGroupTheirs = StringReplace[baseNb, "Dynamic[Global`heldNbHit = \"group-dyn\"]" -> "(Global`heldNbHit = \"bad-group\")"];

		base = heldNbTestCommit[repo, <|"t.nb" -> baseNb|>, {}, "base"];
		ours = heldNbTestCommit[repo, <|"t.nb" -> oursNb|>, {base}, "ours"];
		theirs = heldNbTestCommit[repo, <|"t.nb" -> theirsNb|>, {base}, "theirs"];
		bogusGroupTheirs = heldNbTestCommit[repo, <|"t.nb" -> bogusGroupTheirs|>, {base}, "bad-group"];

		withHeldFEMock[
			$lastCapturedGroups = "";
			merged = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge"];
			mergedGroups = $lastCapturedGroups;
			bogusGroupRes = Quiet[GitMerge[repo, {ours, bogusGroupTheirs}, None, "CommitMessage" -> "merge-bad-group"],
				GitLink`Private`handleConflicts::nbmergefail];
		];
		mergedText = If[MatchQ[merged, _GitObject], GitReadBlob[GitFileBlob[repo, merged, "t.nb"]], ""];
		hit = ValueQ[Global`heldNbHit];
		ClearAll["Global`heldNbWild", "Global`heldNbOwn", "Global`heldNbHit"];
		GitClose[repo];
		{MatchQ[merged, _GitObject],
			StringContainsQ[mergedText, "edited-ours"],
			StringContainsQ[mergedText, "edited-theirs"],
			StringContainsQ[mergedText, "cell-body"],
			StringContainsQ[mergedText, "cell-opt-val"],
			StringContainsQ[mergedText, "cell-opt-name"],
			StringContainsQ[mergedText, "eval"],
			StringContainsQ[mergedText, "uneval"],
			StringContainsQ[mergedText, "seq-eval"],
			StringContainsQ[mergedText, "nb-opt-val"],
			StringContainsQ[mergedText, "nb-opt-name"],
			StringContainsQ[mergedText, "char-enc"],
			StringContainsQ[mergedText, "style-cell"],
			StringContainsQ[mergedText, "scroll-sub"],
			StringContainsQ[mergedText, compCode],
			StringContainsQ[mergedText, "heldNbWild"],
			StringContainsQ[mergedText, "heldNbOwn"],
			StringContainsQ[mergedGroups, "group-dyn"],
			Head[bogusGroupRes],
			hit}
	],
	{True, True, True, True, True, True, True, True, True, True, True, True, True, True, True, True, True, True, Failure, False},
	TestID -> "held-notebook-merges-code-in-all-positions-without-evaluation"
]


(* ::Text:: *)
(*Linear syntax (\!) outside strings in a notebook is still refused by StandardNotebookMerge with handleConflicts::notinert, without evaluating code or interning placeholder symbols.*)


VerificationTest[
	Module[{repo = GitInit[heldNbTestPath["linear-syntax-refused"]], base, ours, theirs, merged, hit},
		ClearAll["Global`heldNbLinHit"];
		base = heldNbTestCommit[repo, <|"t.nb" -> "Notebook[{Cell[\"a\", \"Text\"], Cell[\"b\", \"Text\"]}]"|>, {}, "base"];
		ours = heldNbTestCommit[repo, <|"t.nb" -> "Notebook[{Cell[\"ours\", \"Text\"], Cell[\"b\", \"Text\"]}]"|>, {base}, "ours"];
		theirs = heldNbTestCommit[repo,
			<|"t.nb" -> "Notebook[{Cell[\"a\", \"Text\"], Cell[\\!\\(\\*RowBox[{Global`heldNbLinHit = 1; \"x\"}]\\), \"Text\"]}]"|>,
			{base}, "theirs"];
		merged = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge"];
		hit = ValueQ[Global`heldNbLinHit];
		GitClose[repo];
		{Head[merged], First[merged], hit}
	],
	{Failure, "UnresolvedConflicts", False},
	{GitLink`Private`handleConflicts::notinert},
	TestID -> "held-notebook-still-refuses-linear-syntax-outside-strings"
]


(* ::Subsection:: *)
(*Front End outputs and real notebooks*)


(* ::Text:: *)
(*Front End outputs using StyleBox, FrameBox, LightDarkSwitched, ThemeColor, SystemColor, URL, DirectedInfinity, NotebookObject, InverseFunction, PersistentSymbol, LocalSymbol, and CloudObject all merge cleanly both in a fresh session and after those symbols are used and typeset.*)


VerificationTest[
	Module[{repo = GitInit[heldNbTestPath["fe-outputs-fresh-and-used"]],
			dinfBoxes, invBoxes, persistBoxes, localBoxes, cloudBoxes,
			nb1, nb2, nb3, base, ours, theirs, mergedFresh, mergedAfter},
		nb1 = StringJoin[
			"Notebook[{",
			"Cell[TextData[{\"a \", StyleBox[\"b\", FontWeight -> \"Bold\"]}], \"Text\", ",
				"Background -> LightDarkSwitched[GrayLevel[0.9], GrayLevel[0.1]], ",
				"FontColor -> ThemeColor[\"Accent6\"]],",
			"Cell[BoxData[FrameBox[\"f\"]], \"Output\", Background -> SystemColor[\"Window\"]],",
			"Cell[BoxData[Dynamic[CurrentValue[\"MousePosition\"]]], \"Output\"],",
			"Cell[BoxData[GridBox[{{Indeterminate, Nothing}}]], \"Output\"],",
			"Cell[BoxData[ButtonBox[\"ok\", ButtonData -> URL[\"https://example.com\"], ButtonFunction :> Null]], \"Output\"],",
			"Cell[BoxData[TagBox[RowBox[{\"-\", \"\\[Infinity]\"}], DirectedInfinity, Editable -> False]], \"Output\"],",
			"Cell[BoxData[InputFieldBox[Dynamic[PersistentSymbol[\"x\"]]]], \"Output\"],",
			"Cell[BoxData[SliderBox[Dynamic[LocalSymbol[\"x\"]]]], \"Output\"],",
			"Cell[BoxData[TemplateBox[<|\"obj\" -> NotebookObject[\"nb\", \"id\"], \"cloud\" -> CloudObject[\"https://example.com\"]|>, \"Tag\"]], \"Output\"]",
			"}, PageWidth -> DirectedInfinity[1], SpanMaxSize -> DirectedInfinity[1], ",
			"WindowSize -> Sequence[], StyleDefinitions -> FrontEnd`FileName[{\"Wolfram\"}, \"Default.nb\"]]"];
		nb2 = StringReplace[nb1, "\"a \"" -> "\"ours \""];
		nb3 = StringReplace[nb1, "FrameBox[\"f\"]" -> "FrameBox[\"theirs\"]"];

		base = heldNbTestCommit[repo, <|"t.nb" -> nb1|>, {}, "base"];
		ours = heldNbTestCommit[repo, <|"t.nb" -> nb2|>, {base}, "ours"];
		theirs = heldNbTestCommit[repo, <|"t.nb" -> nb3|>, {base}, "theirs"];
		withHeldFEMock[
			mergedFresh = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge-fresh"];
		];

		(* Now use and typeset all of those symbols so their packages and UpValues are loaded. *)
		ToBoxes[Style["x", Bold]];
		ToBoxes[Framed["x"]];
		ToBoxes[Row[{1, 2}]];
		InverseFunction[Sin][0.5];
		dinfBoxes = ToString[ToBoxes[DirectedInfinity[1 + I]], InputForm];
		invBoxes = ToString[ToBoxes[InverseFunction[f]], InputForm];
		persistBoxes = ToString[ToBoxes[InputField[Dynamic[PersistentSymbol["x"]]]], InputForm];
		localBoxes = ToString[ToBoxes[Slider[Dynamic[LocalSymbol["x"]]]], InputForm];
		cloudBoxes = Quiet[ToString[ToBoxes[CloudObject["https://example.com"]], InputForm]];
		nb1 = StringJoin[
			"Notebook[{",
			"Cell[TextData[{\"a \", StyleBox[\"b\", FontWeight -> \"Bold\"]}], \"Text\"],",
			"Cell[BoxData[FrameBox[\"f\"]], \"Output\"],",
			"Cell[BoxData[", dinfBoxes, "], \"Output\"],",
			"Cell[BoxData[", invBoxes, "], \"Output\"],",
			"Cell[BoxData[", persistBoxes, "], \"Output\"],",
			"Cell[BoxData[", localBoxes, "], \"Output\"],",
			"Cell[BoxData[", cloudBoxes, "], \"Output\"]",
			"}, PageWidth -> Infinity, SpanMaxSize -> DirectedInfinity[1]]"];
		nb2 = StringReplace[nb1, "\"a \"" -> "\"ours \""];
		nb3 = StringReplace[nb1, "FrameBox[\"f\"]" -> "FrameBox[\"theirs\"]"];
		base = heldNbTestCommit[repo, <|"t2.nb" -> nb1|>, {}, "base2"];
		ours = heldNbTestCommit[repo, <|"t2.nb" -> nb2|>, {base}, "ours2"];
		theirs = heldNbTestCommit[repo, <|"t2.nb" -> nb3|>, {base}, "theirs2"];
		withHeldFEMock[
			mergedAfter = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge-after"];
		];
		GitClose[repo];
		{MatchQ[mergedFresh, _GitObject], MatchQ[mergedAfter, _GitObject]}
	],
	{True, True},
	TestID -> "held-notebook-merges-fe-outputs-fresh-and-after-use"
]


(* ::Text:: *)
(*All of GitLink's own documentation notebooks and the shipped Core.nb stylesheet (when installed) parse cleanly with heldNotebook.*)


VerificationTest[
	Module[{repoRoot, docNbs, coreNb, badDocs, coreOk},
		repoRoot = ParentDirectory[If[StringQ[$GitLinkTestDirectory], $GitLinkTestDirectory, NotebookDirectory[]]];
		docNbs = FileNames["*.nb", FileNameJoin[{repoRoot, "GitLink", "Documentation"}], Infinity];
		badDocs = Select[docNbs, !MatchQ[GitLink`Private`heldNotebook[ReadString[#]], HoldComplete[_Notebook]]&];
		coreNb = FileNameJoin[{$InstallationDirectory, "SystemFiles", "FrontEnd", "StyleSheets", "Core.nb"}];
		coreOk = !FileExistsQ[coreNb] ||
			MatchQ[GitLink`Private`heldNotebook[ReadString[coreNb]], HoldComplete[_Notebook]];
		{Length[docNbs] > 0, badDocs, coreOk}
	],
	{True, {}, True},
	TestID -> "held-notebook-parses-gitlink-docs-and-core-stylesheet"
]


(* ::Subsection:: *)
(*Symbol pollution cleanup*)


(* ::Text:: *)
(*Failed heldNotebook calls remove newly created unused symbols across System`, Global`, GitLink`, FrontEnd`, and custom contexts, including accented Front End \[Name] escapes and line-continuation-split names.*)


VerificationTest[
	Module[{res1, res2, res3},
		res1 = GitLink`Private`heldNotebook[
			"NotANotebook[heldNbFailSysSym + Global`heldNbFailGlobSym + GitLink`heldNbFailGLSym + " <>
			"FrontEnd`heldNbFailFESym + HeldNbFailCtx`failSym]"];
		res2 = GitLink`Private`heldNotebook[
			"Notebook[{Cell[heldNbSynSys + HeldNbSynCtx`sym + caf\\[EAcute]Fe + Gr\\[ODoubleDot]fb + fb\\[Degree] + " <>
			"$CellContext`caf\\[EAcute]Fe + heldNbSplit\\\nSym, \"Text\"], ("];
		res3 = GitLink`Private`heldNotebook[
			"Notebook[{Cell[heldNbLinSys + \\!x, \"Text\"]}]"];
		{res1, res2, res3,
			NameQ["System`heldNbFailSysSym"],
			NameQ["Global`heldNbFailGlobSym"],
			NameQ["GitLink`heldNbFailGLSym"],
			NameQ["FrontEnd`heldNbFailFESym"],
			NameQ["HeldNbFailCtx`failSym"],
			NameQ["System`heldNbSynSys"],
			NameQ["HeldNbSynCtx`sym"],
			NameQ["System`caf\[EAcute]Fe"],
			NameQ["System`Gr\[ODoubleDot]fb"],
			NameQ["System`fb\[Degree]"],
			NameQ["$CellContext`caf\[EAcute]Fe"],
			NameQ["System`heldNbSplitSym"],
			NameQ["System`heldNbLinSys"]}
	],
	{$Failed, $Failed, Missing["NotInert"],
		False, False, False, False, False, False, False, False, False, False, False, False, False},
	TestID -> "held-notebook-cleans-up-symbols-on-failure"
]


(* ::Text:: *)
(*StandardNotebookMerge cleans up newly created unused symbols after merging (both on success and on failure) without writing Removed[...] into the merged blob, while leaving pre-existing symbols intact.*)


VerificationTest[
	Module[{repo = GitInit[heldNbTestPath["symbol-cleanup-merge"]], base, ours, theirs, merged, mergedText,
			theirsBad, failedMerge, existingVal},
		Global`heldNbPreExisting = 12345;
		base = heldNbTestCommit[repo,
			<|"a.nb" -> "Notebook[{Cell[\"a\", \"Text\"], Cell[\"b\", \"Text\"]}]"|>, {}, "base"];
		ours = heldNbTestCommit[repo,
			<|"a.nb" -> "Notebook[{Cell[BoxData[heldNbMergeSysSym], \"Output\"], Cell[\"b\", \"Text\"]}]"|>,
			{base}, "ours"];
		theirs = heldNbTestCommit[repo,
			<|"a.nb" -> "Notebook[{Cell[\"a\", \"Text\"], Cell[BoxData[HeldNbMergeCtx`sym], \"Output\"], " <>
				"Cell[BoxData[Global`heldNbMergeGlobSym], \"Output\"]}]"|>,
			{base}, "theirs"];
		theirsBad = heldNbTestCommit[repo,
			<|"a.nb" -> "Notebook[{Cell[heldNbBadMergeSysSym, \"Text\"], ("|>,
			{base}, "theirs-bad"];

		withHeldFEMock[
			merged = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge"];
			failedMerge = Quiet[GitMerge[repo, {ours, theirsBad}, None, "CommitMessage" -> "merge-bad"],
				GitLink`Private`handleConflicts::gitreadbloberr];
		];

		mergedText = If[MatchQ[merged, _GitObject], GitReadBlob[GitFileBlob[repo, merged, "a.nb"]], ""];
		existingVal = Global`heldNbPreExisting;
		ClearAll[Global`heldNbPreExisting];
		GitClose[repo];
		{MatchQ[merged, _GitObject],
			StringContainsQ[mergedText, "heldNbMergeSysSym"],
			StringContainsQ[mergedText, "heldNbMergeGlobSym"],
			StringContainsQ[mergedText, "HeldNbMergeCtx`sym"],
			!StringContainsQ[mergedText, "Removed"],
			Head[failedMerge],
			existingVal,
			NameQ["System`heldNbMergeSysSym"],
			NameQ["Global`heldNbMergeGlobSym"],
			NameQ["HeldNbMergeCtx`sym"],
			NameQ["System`heldNbBadMergeSysSym"]}
	],
	{True, True, True, True, True, Failure, 12345, False, False, False, False},
	TestID -> "standard-notebook-merge-cleans-up-created-symbols"
]


(* ::Text:: *)
(*Cleanup preserves symbols that a package defines during NotebookMerge3 as well as unrelated symbols (including non-ASCII symbols) created concurrently inside the $NewSymbol capture window, both on successful merges and on syntax-error parses.*)


VerificationTest[
	Module[{repo = GitInit[heldNbTestPath["symbol-cleanup-ownership"]], base, ours, theirs, merged,
			adoptedVal, concWinOk, synRes, synBadCleaned, concSynOk, concNonAsciiOk, inHook = False},
		Quiet[Remove[
			"HeldNbAdoptedPkg`fn", "HeldNbConcWinCtx`sym", "System`heldNbSynBadSys",
			"HeldNbSynBadCtx`sym", "HeldNbConcSynCtx`sym", "HeldNbConcNonAscii`\[Alpha]",
			"Gr\[ODoubleDot]\[SZ]eHeldNb`x"]];

		base = heldNbTestCommit[repo,
			<|"a.nb" -> "Notebook[{Cell[\"a\", \"Text\"], Cell[\"b\", \"Text\"]}]"|>, {}, "base"];
		ours = heldNbTestCommit[repo,
			<|"a.nb" -> "Notebook[{Cell[\"ours\", \"Text\"], Cell[\"b\", \"Text\"]}]"|>, {base}, "ours"];
		theirs = heldNbTestCommit[repo,
			<|"a.nb" -> "Notebook[{Cell[\"a\", \"Text\"], Cell[\"theirs\", \"Text\", CellTags -> {HeldNbAdoptedPkg`fn}]}]"|>,
			{base}, "theirs"];

		Internal`InheritedBlock[{ToExpression},
			Unprotect[ToExpression];
			PrependTo[DownValues[ToExpression],
				HoldPattern[ToExpression[s_String, args___]] /; !TrueQ[inHook] && StringContainsQ[s, "HeldNbAdoptedPkg`fn"] :>
					Block[{inHook = True},
						Symbol["HeldNbConcWinCtx`sym"];
						ToExpression[s, args]
					]];
			Block[{UsingFrontEnd = Identity,
					MathLink`CallFrontEnd = Function[req,
						ToExpression["HeldNbAdoptedPkg`fn[x_] := x + 1"];
						Replace[HoldComplete[req],
							HoldComplete[Verbatim[Unevaluated][FrontEnd`NotebookToString[nb_, ___]] | FrontEnd`NotebookToString[nb_, ___]] :>
								ToString[Unevaluated[nb], InputForm]],
						HoldAllComplete]},
				merged = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "merge"];
			];
		];

		adoptedVal = ToExpression["HeldNbAdoptedPkg`fn[41]"];
		concWinOk = NameQ["HeldNbConcWinCtx`sym"];

		(* Syntax-error fallback cleans up symbols present in the notebook text while sparing concurrent ones,
		   including concurrent non-ASCII symbols even when the notebook mentions \[Alpha] and x in cell text. *)
		Internal`InheritedBlock[{ToExpression},
			Unprotect[ToExpression];
			PrependTo[DownValues[ToExpression],
				HoldPattern[ToExpression[s_String, args___]] /; !TrueQ[inHook] && StringContainsQ[s, "heldNbSynBadSys"] :>
					Block[{inHook = True},
						Symbol["HeldNbConcSynCtx`sym"];
						Symbol["HeldNbConcNonAscii`\[Alpha]"];
						Symbol["Gr\[ODoubleDot]\[SZ]eHeldNb`x"];
						ToExpression[s, args]
					]];
			synRes = GitLink`Private`heldNotebook[
				"Notebook[{Cell[\"text with \\[Alpha] and x\", \"Text\"], Cell[heldNbSynBadSys + HeldNbSynBadCtx`sym, \"Text\"], ("];
		];
		synBadCleaned = !NameQ["System`heldNbSynBadSys"] && !NameQ["HeldNbSynBadCtx`sym"];
		concSynOk = NameQ["HeldNbConcSynCtx`sym"];
		concNonAsciiOk = NameQ["HeldNbConcNonAscii`\[Alpha]"] && NameQ["Gr\[ODoubleDot]\[SZ]eHeldNb`x"];

		Quiet[Remove[
			"HeldNbAdoptedPkg`fn", "HeldNbConcWinCtx`sym", "System`heldNbSynBadSys",
			"HeldNbSynBadCtx`sym", "HeldNbConcSynCtx`sym", "HeldNbConcNonAscii`\[Alpha]",
			"Gr\[ODoubleDot]\[SZ]eHeldNb`x"]];
		GitClose[repo];
		{MatchQ[merged, _GitObject], adoptedVal, concWinOk, synRes, synBadCleaned, concSynOk, concNonAsciiOk}
	],
	{True, 42, True, $Failed, True, True, True},
	TestID -> "standard-notebook-merge-cleanup-preserves-adopted-and-concurrent-symbols"
]


(* ::Subsection:: *)
(*Signed notebook detection*)


(* ::Text:: *)
(*Signed notebooks are refused regardless of whether the file is 300 characters or shorter, has trailing comments after the signature line, or uses CRLF/CR line endings, while unsigned notebooks that merely mention NotebookSignature inside cell text still merge.*)


VerificationTest[
	Module[{repo = GitInit[heldNbTestPath["signed-notebooks"]], base, ours, shortSigned, paddedSigned, crlfSigned,
			mentionText, checkSigned, r1, r2, r3, r4},
		base = heldNbTestCommit[repo, <|"s.nb" -> "Notebook[{Cell[\"a\", \"Text\"], Cell[\"b\", \"Text\"]}]"|>, {}, "base"];
		ours = heldNbTestCommit[repo, <|"s.nb" -> "Notebook[{Cell[\"ours\", \"Text\"], Cell[\"b\", \"Text\"]}]"|>, {base}, "ours"];
		shortSigned = heldNbTestCommit[repo,
			<|"s.nb" -> "Notebook[{Cell[\"theirs\", \"Text\"]}]\n(* NotebookSignature abc123 *)\n"|>,
			{base}, "short-signed"];
		paddedSigned = heldNbTestCommit[repo,
			<|"s.nb" -> "Notebook[{Cell[\"theirs\", \"Text\"]}]\n(* NotebookSignature abc123 *)\n(* " <>
				StringRepeat["x", 400] <> " *)\n"|>,
			{base}, "padded-signed"];
		crlfSigned = heldNbTestCommit[repo,
			<|"s.nb" -> "Notebook[{Cell[\"theirs\", \"Text\"]}]\r\n(* NotebookSignature abc123 *)\r\n"|>,
			{base}, "crlf-signed"];
		mentionText = heldNbTestCommit[repo,
			<|"s.nb" -> "Notebook[{Cell[\"a\", \"Text\"], Cell[\"Note: (* NotebookSignature abc123 *) ends signed files.\", \"Text\"]}]"|>,
			{base}, "mention-text"];

		checkSigned[theirs_] := Module[{emitted = False, res},
			Quiet[
				Check[res = GitMerge[repo, {ours, theirs}, None, "CommitMessage" -> "m"],
					emitted = True,
					GitLink`Private`handleConflicts::signednb],
				GitLink`Private`handleConflicts::signednb];
			{Head[res], First[res], emitted}
		];

		r1 = checkSigned[shortSigned];
		r2 = checkSigned[paddedSigned];
		r3 = checkSigned[crlfSigned];
		withHeldFEMock[
			r4 = GitMerge[repo, {ours, mentionText}, None, "CommitMessage" -> "m4"];
		];
		GitClose[repo];
		{r1, r2, r3, MatchQ[r4, _GitObject]}
	],
	{{Failure, "UnresolvedConflicts", True},
		{Failure, "UnresolvedConflicts", True},
		{Failure, "UnresolvedConflicts", True},
		True},
	TestID -> "standard-notebook-merge-refuses-short-and-padded-signed-notebooks"
]


Scan[GitClose, Cases[GitRepos[], (path_String -> repo_GitRepo) /; StringStartsQ[path, $HeldNbTestDirectory] :> repo]];
DeleteDirectory[$HeldNbTestDirectory, DeleteContents -> True];


EndTestSection[]
