(* ::Package:: *)

(* Tests for NotebookMerge3 option deduplication/sorting, scoped purging, and group-state validation. *)

BeginTestSection["NotebookMerge3"]


Needs["GitLink`"];

(* Captures the held Notebook and group states passed to FrontEnd`NotebookToString without evaluating them. *)
SetAttributes[runMerge3, HoldAllComplete];
runMerge3[a_, l_, r_] :=
	Module[{captured = None, result},
		Block[{UsingFrontEnd = Identity,
				MathLink`CallFrontEnd = Function[expr,
					Replace[HoldComplete[expr],
						HoldComplete[Verbatim[Unevaluated][FrontEnd`NotebookToString[nb_, groups_]] | FrontEnd`NotebookToString[nb_, groups_]] :> (
							captured = HoldComplete[nb, groups];
							"MERGED"
						)],
					HoldAllComplete]},
			result = NotebookMerge3`NotebookMerge3[HoldComplete[a], HoldComplete[l], HoldComplete[r]];
		];
		{result, captured}
	];

(* Exercises the direct Notebook[...] overload (with pre-built Notebook expressions). *)
runMerge3Direct[a_, l_, r_] :=
	Module[{captured = None, result},
		Block[{UsingFrontEnd = Identity,
				MathLink`CallFrontEnd = Function[expr,
					Replace[HoldComplete[expr],
						HoldComplete[Verbatim[Unevaluated][FrontEnd`NotebookToString[nb_, groups_]] | FrontEnd`NotebookToString[nb_, groups_]] :> (
							captured = HoldComplete[nb, groups];
							"MERGED"
						)],
					HoldAllComplete]},
			result = NotebookMerge3`NotebookMerge3[a, l, r];
		];
		{result, captured}
	];


(* ::Subsection:: *)
(*Option deduplication and sorting*)


(* ::Text:: *)
(*Duplicate notebook options keep only the first effective setting rather than letting Sort promote a shadowed later rule such as DynamicUpdating -> Automatic or Evaluator -> Automatic over an earlier disabling rule.*)


VerificationTest[
	Module[{res, cap},
		ClearAll[Global`nm3OptHit];
		{res, cap} = runMerge3[
			Notebook[{Cell["a", "Text"], Cell["b", "Text"]},
				DynamicUpdating -> False, DynamicUpdating -> Automatic,
				Evaluator -> None, Evaluator -> Automatic,
				NotebookDynamicExpression :> None, NotebookDynamicExpression -> (Global`nm3OptHit = 1)],
			Notebook[{Cell["ours", "Text"], Cell["b", "Text"]},
				DynamicUpdating -> False, "DynamicUpdating" -> Automatic,
				Evaluator -> None, Evaluator -> Automatic,
				NotebookDynamicExpression :> None, NotebookDynamicExpression -> (Global`nm3OptHit = 2)],
			Notebook[{Cell["a", "Text"], Cell["theirs", "Text"]},
				DynamicUpdating -> False, DynamicUpdating -> Automatic,
				Evaluator -> None, Evaluator -> Automatic,
				NotebookDynamicExpression :> None, NotebookDynamicExpression -> (Global`nm3OptHit = 3)]
		];
		{res,
			cap === HoldComplete[
				Notebook[{Cell["ours", "Text"], Cell["theirs", "Text"]},
					DynamicUpdating -> False, Evaluator -> None, NotebookDynamicExpression :> None],
				{}],
			ValueQ[Global`nm3OptHit]}
	],
	{"MERGED", True, False},
	TestID -> "notebook-merge3-deduplicates-options-keeping-first"
]


(* ::Text:: *)
(*Regression tests: conflicting changes to the same option name across branches (including Rule vs RuleDelayed, string vs symbol names, and edits that would otherwise merge into duplicate option names such as inserting Saveable while the other branch rewrites WindowTitle into Saveable) fail cleanly.*)


VerificationTest[
	Module[{r1, c1, r2, c2, r3, c3, r4, c4},
		{r1, c1} = runMerge3[
			Notebook[{Cell["a", "Text"]}, DynamicUpdating -> False],
			Notebook[{Cell["a", "Text"]}, DynamicUpdating -> True],
			Notebook[{Cell["a", "Text"]}, DynamicUpdating :> Automatic]
		];
		{r2, c2} = runMerge3[
			Notebook[{Cell["a", "Text"]}, Background -> White],
			Notebook[{Cell["a", "Text"]}, Background -> White, Evaluator -> None],
			Notebook[{Cell["a", "Text"]}, Background -> White, Evaluator -> Automatic]
		];
		(* Exercises the post-merge duplicate-option check: ours inserts Saveable while theirs replaces WindowTitle with Saveable. *)
		{r3, c3} = runMerge3[
			Notebook[{Cell["a", "Text"]}, Background -> 1, WindowTitle -> "c"],
			Notebook[{Cell["a", "Text"]}, Background -> 1, Saveable -> False, WindowTitle -> "c"],
			Notebook[{Cell["a", "Text"]}, Background -> 1, Saveable -> True]
		];
		(* Concurrent string vs symbol option addition must conflict rather than emitting both. *)
		{r4, c4} = runMerge3[
			Notebook[{Cell["a", "Text"]}, Background -> 1],
			Notebook[{Cell["a", "Text"]}, Background -> 1, WindowTitle -> "l"],
			Notebook[{Cell["a", "Text"]}, Background -> 1, "WindowTitle" -> "r"]
		];
		{r1, c1, r2, c2, r3, c3, r4, c4}
	],
	{$Failed, None, $Failed, None, $Failed, None, $Failed, None},
	TestID -> "notebook-merge3-conflicting-same-option-fails"
]


(* ::Text:: *)
(*Duplicate ScrollingOptions and PrintingOptions sub-option lists are combined (keeping the first setting per sub-option, without evaluating sub-option rules or firing UpValues), while duplicate NotebookEventActions and TaggingRules keep only the first rule.*)


VerificationTest[
	Module[{res, cap, resSub, capSub, resConflict, hitSub, resEmpty, capEmpty, nbStr, nbA, nbL, nbR, nbC1, nbC2, nbC3},
		ClearAll["Global`nm3ScrollHit", "Global`nm3ScrollSubHit", "Global`nm3ScrollUpSym"];
		Global`nm3ScrollUpSym /: _[___, Global`nm3ScrollUpSym, ___] := (Global`nm3ScrollSubHit = 99; "BAD");
		{res, cap} = runMerge3[
			Notebook[{Cell["a", "Text"], Cell["b", "Text"]},
				ScrollingOptions -> {"VerticalScrollRange" -> Fit},
				ScrollingOptions -> {"HorizontalScrollRange" -> 500, "VerticalScrollRange" -> 100},
				PrintingOptions -> {"FacingPages" -> True},
				PrintingOptions -> {"FirstPageFace" -> Left, "FacingPages" -> False},
				NotebookEventActions -> {},
				NotebookEventActions -> {"WindowClose" :> (Global`nm3ScrollHit = 1)},
				TaggingRules -> {"k" -> 1},
				TaggingRules -> {"k2" -> 2}],
			Notebook[{Cell["ours", "Text"], Cell["b", "Text"]},
				ScrollingOptions -> {"VerticalScrollRange" -> Fit},
				ScrollingOptions -> {"HorizontalScrollRange" -> 500, "VerticalScrollRange" -> 100},
				PrintingOptions -> {"FacingPages" -> True},
				PrintingOptions -> {"FirstPageFace" -> Left, "FacingPages" -> False},
				NotebookEventActions -> {},
				NotebookEventActions -> {"WindowClose" :> (Global`nm3ScrollHit = 2)},
				TaggingRules -> {"k" -> 1},
				TaggingRules -> {"k2" -> 2}],
			Notebook[{Cell["a", "Text"], Cell["theirs", "Text"]},
				ScrollingOptions -> {"VerticalScrollRange" -> Fit},
				ScrollingOptions -> {"HorizontalScrollRange" -> 500, "VerticalScrollRange" -> 100},
				PrintingOptions -> {"FacingPages" -> True},
				PrintingOptions -> {"FirstPageFace" -> Left, "FacingPages" -> False},
				NotebookEventActions -> {},
				NotebookEventActions -> {"WindowClose" :> (Global`nm3ScrollHit = 3)},
				TaggingRules -> {"k" -> 1},
				TaggingRules -> {"k2" -> 2}]
		];
		(* Regression: combining duplicate ScrollingOptions/PrintingOptions parsed via heldNotebook must not evaluate sub-option rules or fire UpValues. *)
		nbStr[c1_, c2_] :=
			"Notebook[{Cell[\"" <> c1 <> "\", \"Text\"], Cell[\"" <> c2 <> "\", \"Text\"]}, " <>
			"ScrollingOptions -> {\"VerticalScrollRange\" -> Fit}, " <>
			"ScrollingOptions -> {(Global`nm3ScrollSubHit = 1) -> 2, (Global`nm3ScrollSubHit = 2) :> 3, Global`nm3ScrollUpSym -> 4}, " <>
			"PrintingOptions -> {\"FacingPages\" -> True}, " <>
			"PrintingOptions -> {(Global`nm3ScrollSubHit = 3) -> 4}]";
		nbA = GitLink`Private`heldNotebook[nbStr["a", "b"]];
		nbL = GitLink`Private`heldNotebook[nbStr["ours", "b"]];
		nbR = GitLink`Private`heldNotebook[nbStr["a", "theirs"]];
		nbC1 = GitLink`Private`heldNotebook["Notebook[{Cell[\"a\", \"Text\"]}, Background -> 1, WindowTitle -> \"c\"]"];
		nbC2 = GitLink`Private`heldNotebook["Notebook[{Cell[\"a\", \"Text\"]}, Background -> 1, ScrollingOptions -> {(Global`nm3ScrollSubHit = 4) -> 1}, WindowTitle -> \"c\"]"];
		nbC3 = GitLink`Private`heldNotebook["Notebook[{Cell[\"a\", \"Text\"]}, Background -> 1, ScrollingOptions -> {(Global`nm3ScrollSubHit = 5) -> 2}]"];
		{resSub, capSub, resConflict} = Module[{c1 = None, r1, r2},
			Block[{UsingFrontEnd = Identity,
					MathLink`CallFrontEnd = Function[expr,
						Replace[HoldComplete[expr],
							HoldComplete[Verbatim[Unevaluated][FrontEnd`NotebookToString[nb_, groups_]] | FrontEnd`NotebookToString[nb_, groups_]] :> (
								c1 = HoldComplete[nb, groups];
								"MERGED"
							)],
						HoldAllComplete]},
				r1 = NotebookMerge3`NotebookMerge3[nbA, nbL, nbR];
				r2 = NotebookMerge3`NotebookMerge3[nbC1, nbC2, nbC3];
			];
			{r1, c1, r2}
		];
		{resEmpty, capEmpty} = runMerge3[
			Notebook[{Cell["a", "Text"]}, ScrollingOptions -> {}, ScrollingOptions -> {}],
			Notebook[{Cell["a", "Text"]}, ScrollingOptions -> {}, ScrollingOptions -> {}],
			Notebook[{Cell["a", "Text"]}, ScrollingOptions -> {}, ScrollingOptions -> {}]
		];
		hitSub = ValueQ[Global`nm3ScrollSubHit];
		ClearAll["Global`nm3ScrollUpSym"];
		{res,
			cap === HoldComplete[
				Notebook[{Cell["ours", "Text"], Cell["theirs", "Text"]},
					NotebookEventActions -> {},
					PrintingOptions -> {"FacingPages" -> True, "FirstPageFace" -> Left},
					ScrollingOptions -> {"VerticalScrollRange" -> Fit, "HorizontalScrollRange" -> 500},
					TaggingRules -> {"k" -> 1}],
				{}],
			ValueQ[Global`nm3ScrollHit],
			resSub,
			MatchQ[capSub, HoldComplete[_Notebook, {}]],
			resConflict,
			hitSub,
			resEmpty,
			capEmpty === HoldComplete[Notebook[{Cell["a", "Text"]}, ScrollingOptions -> {}], {}]}
	],
	{"MERGED", True, False, "MERGED", True, $Failed, False, "MERGED", True},
	TestID -> "notebook-merge3-combines-scrolling-and-printing-options-without-evaluation"
]


(* ::Text:: *)
(*Regression tests: invalid input option lists (such as 1-argument Rule[WindowSize] and non-option arguments that one branch deletes) fail cleanly up front, while nested option lists and held WindowSize -> Sequence[] merge cleanly.*)


VerificationTest[
	Module[{rBad1, rBad2, rNested, capNested, rSeq, capSeq},
		rBad1 = First @ runMerge3[
			Notebook[{Cell["a", "Text"]}, Rule[WindowSize]],
			Notebook[{Cell["a", "Text"]}, WindowSize -> {800, 600}],
			Notebook[{Cell["a", "Text"]}, WindowSize -> {800, 600}]
		];
		rBad2 = First @ runMerge3[
			Notebook[{Cell["a", "Text"]}, Background -> White, "notAnOption"],
			Notebook[{Cell["a", "Text"]}, Background -> White, "notAnOption"],
			Notebook[{Cell["a", "Text"]}, Background -> White]
		];
		{rNested, capNested} = runMerge3[
			Notebook[{Cell["a", "Text"], Cell["b", "Text"]}, {Background -> White, {WindowTitle -> "t"}}],
			Notebook[{Cell["ours", "Text"], Cell["b", "Text"]}, {Background -> White, {WindowTitle -> "t"}}],
			Notebook[{Cell["a", "Text"], Cell["theirs", "Text"]}, {Background -> White, {WindowTitle -> "t"}}]
		];
		{rSeq, capSeq} = runMerge3[
			Notebook[{Cell["a", "Text"], Cell["b", "Text"]}, WindowSize -> Sequence[]],
			Notebook[{Cell["ours", "Text"], Cell["b", "Text"]}, WindowSize -> Sequence[]],
			Notebook[{Cell["a", "Text"], Cell["theirs", "Text"]}, WindowSize -> Sequence[]]
		];
		{rBad1, rBad2, rNested,
			capNested === HoldComplete[Notebook[{Cell["ours", "Text"], Cell["theirs", "Text"]}, Background -> White, WindowTitle -> "t"], {}],
			rSeq,
			capSeq === HoldComplete[Notebook[{Cell["ours", "Text"], Cell["theirs", "Text"]}, WindowSize -> Sequence[]], {}]}
	],
	{$Failed, $Failed, "MERGED", True, "MERGED", True},
	TestID -> "notebook-merge3-invalid-option-sequence-fails"
]


(* ::Subsection:: *)
(*Scoped purgeOpts*)


(* ::Text:: *)
(*purgeOpts strips WindowSize, WindowMargins, and FrontEndVersion at the top-level notebook option level and inside StyleDefinitions -> Notebook[...], without evaluating held RHSs or mutating rules inside NotebookDynamicExpression, NotebookEventActions, or TaggingRules.*)


VerificationTest[
	Module[{res, cap},
		ClearAll[Global`nm3PurgeOptHit];
		{res, cap} = runMerge3[
			Notebook[{Cell["a", "Text"], Cell["b", "Text"]},
				WindowSize -> {800, 600},
				WindowMargins -> {{0, Automatic}, {Automatic, 0}},
				FrontEndVersion -> "14.0",
				NotebookDynamicExpression :> f[WindowSize -> {1, 2}, FrontEndVersion -> "x"],
				NotebookEventActions -> {"WindowClose" :> g[WindowMargins -> 0]},
				TaggingRules -> <|"w" -> (WindowSize -> {3, 4})|>,
				StyleDefinitions -> Notebook[{Cell[StyleData[StyleDefinitions -> "Default.nb"]], Global`nm3PurgeOptHit = 1},
					WindowSize -> {500, 500}, Background -> White]],
			Notebook[{Cell["ours", "Text"], Cell["b", "Text"]},
				WindowSize -> {900, 700},
				NotebookDynamicExpression :> f[WindowSize -> {1, 2}, FrontEndVersion -> "x"],
				NotebookEventActions -> {"WindowClose" :> g[WindowMargins -> 0]},
				TaggingRules -> <|"w" -> (WindowSize -> {3, 4})|>,
				StyleDefinitions -> Notebook[{Cell[StyleData[StyleDefinitions -> "Default.nb"]], Global`nm3PurgeOptHit = 1},
					Background -> White]],
			Notebook[{Cell["a", "Text"], Cell["theirs", "Text"]},
				WindowSize -> {640, 480},
				FrontEndVersion -> "15.0",
				NotebookDynamicExpression :> f[WindowSize -> {1, 2}, FrontEndVersion -> "x"],
				NotebookEventActions -> {"WindowClose" :> g[WindowMargins -> 0]},
				TaggingRules -> <|"w" -> (WindowSize -> {3, 4})|>,
				StyleDefinitions -> Notebook[{Cell[StyleData[StyleDefinitions -> "Default.nb"]], Global`nm3PurgeOptHit = 1},
					WindowSize -> {700, 700}, Background -> White]]
		];
		{res,
			cap === HoldComplete[
				Notebook[{Cell["ours", "Text"], Cell["theirs", "Text"]},
					NotebookDynamicExpression :> f[WindowSize -> {1, 2}, FrontEndVersion -> "x"],
					NotebookEventActions -> {"WindowClose" :> g[WindowMargins -> 0]},
					StyleDefinitions -> Notebook[{Cell[StyleData[StyleDefinitions -> "Default.nb"]], Global`nm3PurgeOptHit = 1},
						Background -> White],
					TaggingRules -> <|"w" -> (WindowSize -> {3, 4})|>,
					WindowSize -> {900, 700}],
				{}],
			ValueQ[Global`nm3PurgeOptHit]}
	],
	{"MERGED", True, False},
	TestID -> "notebook-merge3-scoped-purge-opts"
]


(* ::Subsection:: *)
(*Scoped purgeBoxes*)


(* ::Text:: *)
(*purgeBoxes strips ExpressionUUID and ImageSizeCache only from Cell and box option positions (keeping ImageSizeCache on StyleData cells), without mutating rules inside held code arguments or evaluating held expressions.*)


VerificationTest[
	Module[{cells, expected, cleaned, hit},
		ClearAll["Global`nm3PurgeBoxHit", "Global`nm3WildBox"];
		Global`nm3WildBox /: _[___, Global`nm3WildBox, ___] := (Global`nm3PurgeBoxHit = 99; "BAD");
		cells = List @@ Map[HoldComplete, HoldComplete[
			Cell[TextData[{"hi ", Cell[BoxData[RowBox[{"x"}]], ExpressionUUID -> "inline-u", ImageSizeCache -> {1, 2}]}],
				"Text", ExpressionUUID -> "top-u", ImageSizeCache -> {3, 4}],
			Cell[StyleData["Section"], ExpressionUUID -> "style-u", ImageSizeCache -> {5, 6}],
			Cell[BoxData[GraphicsBox[{
				InsetBox[Cell["in", "Text", ExpressionUUID -> "inset-u", ImageSizeCache -> {7, 8}]],
				Dynamic[ImageSizeCache -> {9, 10}],
				ImageSizeCache -> {11, 12},
				Global`nm3PurgeBoxHit = 1}, ImageSize -> 100, ImageSizeCache -> {13, 14}]], "Output"],
			Cell[BoxData[DynamicBox[f[ImageSizeCache -> {15, 16}, Global`nm3PurgeBoxHit = 2],
				ImageSizeCache -> {17, 18}, TrackedSymbols :> {x}]], "Output"],
			Cell[BoxData[DynamicModuleBox[{x = (ImageSizeCache -> {19, 20}), Global`nm3PurgeBoxHit = 3},
				DynamicBox[ToBoxes[x], ImageSizeCache -> {21, 22}],
				ImageSizeCache -> {23, 24}]], "Output"],
			Cell[BoxData[DynamicWrapperBox[
				GraphicsBox[{}, ImageSizeCache -> {25, 26}],
				(ImageSizeCache -> {27, 28}; Global`nm3PurgeBoxHit = 4),
				ImageSizeCache -> {29, 30}]], "Output"],
			Cell[BoxData[DynamicWrapperBox[ImageSizeCache -> {31, 32}, Global`nm3PurgeBoxHit = 5]], "Output"],
			Cell[BoxData[InterpretationBox[
				RowBox[{"x"}],
				Hold[ImageSizeCache -> {33, 34}, Global`nm3PurgeBoxHit = 6],
				ImageSizeCache -> {35, 36}]], "Output"],
			Cell[BoxData[Function[ImageSizeCache -> {37, 38}]], "Output"],
			Cell[BoxData[HoldComplete[ImageSizeCache -> {39, 40}]], "Output"],
			Cell[BoxData[ActionMenuBox["m", {"a" :> {GraphicsBox[{}, ImageSizeCache -> {41, 42}]},
				DynamicBox["lbl", ImageSizeCache -> {61, 62}] :> {GraphicsBox[{}, ImageSizeCache -> {63, 64}]}},
				ImageSizeCache -> {43, 44}]], "Output"],
			Cell["c", "Text", CellDynamicExpression :> (ImageSizeCache -> {45, 46}; ExpressionUUID -> "keep")],
			Cell[BoxData[DynamicModuleBox[{GridBox[{{Cell["x", ExpressionUUID -> "u"]}}]}]], "Output"],
			Cell[BoxData[TemplateBox[<|"box" -> DynamicBox["x", ImageSizeCache -> {47, 48}],
				"code" :> {Global`nm3PurgeBoxHit = 7, Cell["x", ExpressionUUID -> "keep-u"], GraphicsBox[{}, ImageSizeCache -> {49, 50}]}|>, "Tag"]], "Output"],
			Cell[BoxData[GraphicsBox[{}, ImageSize -> Dynamic[{Global`nm3PurgeBoxHit = 8, GraphicsBox[{}, ImageSizeCache -> {51, 52}]}, ImageSizeCache -> {53, 54}]]], "Output"],
			Cell[BoxData[DynamicModuleBox[{}, Symbol["xBox"][RowBox[{"a"}], ImageSizeCache -> 1]]], "Output"],
			Cell[BoxData[DynamicModuleBox[{}, Global`nm3WildBox[RowBox[{"a"}], ImageSizeCache -> 1]]], "Output"]
		]];
		expected = List @@ Map[HoldComplete, HoldComplete[
			Cell[TextData[{"hi ", Cell[BoxData[RowBox[{"x"}]]]}], "Text"],
			Cell[StyleData["Section"], ImageSizeCache -> {5, 6}],
			Cell[BoxData[GraphicsBox[{
				InsetBox[Cell["in", "Text"]],
				Dynamic[ImageSizeCache -> {9, 10}],
				ImageSizeCache -> {11, 12},
				Global`nm3PurgeBoxHit = 1}, ImageSize -> 100]], "Output"],
			Cell[BoxData[DynamicBox[f[ImageSizeCache -> {15, 16}, Global`nm3PurgeBoxHit = 2],
				TrackedSymbols :> {x}]], "Output"],
			Cell[BoxData[DynamicModuleBox[{x = (ImageSizeCache -> {19, 20}), Global`nm3PurgeBoxHit = 3},
				DynamicBox[ToBoxes[x]]]], "Output"],
			Cell[BoxData[DynamicWrapperBox[
				GraphicsBox[{}],
				(ImageSizeCache -> {27, 28}; Global`nm3PurgeBoxHit = 4)]], "Output"],
			Cell[BoxData[DynamicWrapperBox[ImageSizeCache -> {31, 32}, Global`nm3PurgeBoxHit = 5]], "Output"],
			Cell[BoxData[InterpretationBox[
				RowBox[{"x"}],
				Hold[ImageSizeCache -> {33, 34}, Global`nm3PurgeBoxHit = 6]]], "Output"],
			Cell[BoxData[Function[ImageSizeCache -> {37, 38}]], "Output"],
			Cell[BoxData[HoldComplete[ImageSizeCache -> {39, 40}]], "Output"],
			Cell[BoxData[ActionMenuBox["m", {"a" :> {GraphicsBox[{}, ImageSizeCache -> {41, 42}]},
				DynamicBox["lbl"] :> {GraphicsBox[{}, ImageSizeCache -> {63, 64}]}}]], "Output"],
			Cell["c", "Text", CellDynamicExpression :> (ImageSizeCache -> {45, 46}; ExpressionUUID -> "keep")],
			Cell[BoxData[DynamicModuleBox[{GridBox[{{Cell["x", ExpressionUUID -> "u"]}}]}]], "Output"],
			Cell[BoxData[TemplateBox[<|"box" -> DynamicBox["x"],
				"code" :> {Global`nm3PurgeBoxHit = 7, Cell["x", ExpressionUUID -> "keep-u"], GraphicsBox[{}, ImageSizeCache -> {49, 50}]}|>, "Tag"]], "Output"],
			Cell[BoxData[GraphicsBox[{}, ImageSize -> Dynamic[{Global`nm3PurgeBoxHit = 8, GraphicsBox[{}, ImageSizeCache -> {51, 52}]}]]], "Output"],
			Cell[BoxData[DynamicModuleBox[{}, Symbol["xBox"][RowBox[{"a"}], ImageSizeCache -> 1]]], "Output"],
			Cell[BoxData[DynamicModuleBox[{}, Global`nm3WildBox[RowBox[{"a"}]]]], "Output"]
		]];
		cleaned = (NotebookMerge3`Private`purgeBoxHeld[#, True]& /@ cells) === expected;
		hit = ValueQ[Global`nm3PurgeBoxHit];
		ClearAll["Global`nm3WildBox"];
		{cleaned, hit}
	],
	{True, False},
	TestID -> "notebook-merge3-scoped-purge-boxes"
]


(* ::Text:: *)
(*Machine-dependent ImageSizeCache inside summary-box PaneSelectorBox openers (e.g. SparseArray), TabViewBox tab labels and bodies, ActionMenuBox menu labels, Dynamic trailing options (including inside Times/Plus), and both atomic and heldNotebook-parsed non-atomic Associations, as well as ExpressionUUID on inline cells inside CellFrameLabels and TaggingRules, are still stripped so differing caches/UUIDs do not cause spurious merge conflicts.*)


VerificationTest[
	Module[{sa, mkSaNb, rSa, rTab, rTabLabel, rMenuLabel, rDynOpt, rDynTimes, rDynPlus, rAssoc, rNonAtomic, capNonAtomic, rFrameLbl, rTagGrid, rTagAssoc, parseAndMerge},
		ClearAll[Global`nm3NonAtomicHit];
		parseAndMerge[sA_, sL_, sR_] :=
			Module[{nbA, nbL, nbR, cap = None, res},
				nbA = GitLink`Private`heldNotebook[sA];
				nbL = GitLink`Private`heldNotebook[sL];
				nbR = GitLink`Private`heldNotebook[sR];
				Block[{UsingFrontEnd = Identity,
						MathLink`CallFrontEnd = Function[expr,
							Replace[HoldComplete[expr],
								HoldComplete[Verbatim[Unevaluated][FrontEnd`NotebookToString[nb_, groups_]] | FrontEnd`NotebookToString[nb_, groups_]] :> (
									cap = HoldComplete[nb, groups];
									"MERGED"
								)],
							HoldAllComplete]},
					res = NotebookMerge3`NotebookMerge3[nbA, nbL, nbR];
				];
				{res, cap}
			];
		sa = ToBoxes[SparseArray[{1 -> 1}, 10]];
		mkSaNb[first_, cache_, last_] :=
			Notebook[{
				Cell[first, "Text"],
				Cell[BoxData[sa /. DynamicBox[expr_, opts___] :>
					DynamicBox[expr, ImageSizeCache -> {cache, {0., cache}}, opts]], "Output"],
				Cell[last, "Text"]}];
		rSa = First @ runMerge3Direct[
			mkSaNb["a", 10., "b"],
			mkSaNb["ours", 12., "b"],
			mkSaNb["a", 14., "theirs"]];
		rTab = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell[BoxData[TabViewBox[{1 -> DynamicBox["x", ImageSizeCache -> {10., {0., 10.}}]}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell[BoxData[TabViewBox[{1 -> DynamicBox["x", ImageSizeCache -> {11., {0., 11.}}]}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell[BoxData[TabViewBox[{1 -> DynamicBox["x", ImageSizeCache -> {12., {0., 12.}}]}]], "Output"], Cell["theirs", "Text"]}]
		];
		rTabLabel = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell[BoxData[TabViewBox[{DynamicBox["lbl", ImageSizeCache -> {10., {0., 10.}}] -> "body"}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell[BoxData[TabViewBox[{DynamicBox["lbl", ImageSizeCache -> {11., {0., 11.}}] -> "body"}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell[BoxData[TabViewBox[{DynamicBox["lbl", ImageSizeCache -> {12., {0., 12.}}] -> "body"}]], "Output"], Cell["theirs", "Text"]}]
		];
		rMenuLabel = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell[BoxData[ActionMenuBox["m", {DynamicBox["lbl", ImageSizeCache -> {10., {0., 10.}}] :> 1}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell[BoxData[ActionMenuBox["m", {DynamicBox["lbl", ImageSizeCache -> {11., {0., 11.}}] :> 1}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell[BoxData[ActionMenuBox["m", {DynamicBox["lbl", ImageSizeCache -> {12., {0., 12.}}] :> 1}]], "Output"], Cell["theirs", "Text"]}]
		];
		rDynOpt = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> Dynamic[100, ImageSizeCache -> {10., {0., 10.}}]]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> Dynamic[100, ImageSizeCache -> {11., {0., 11.}}]]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> Dynamic[100, ImageSizeCache -> {12., {0., 12.}}]]], "Output"], Cell["theirs", "Text"]}]
		];
		rDynTimes = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> {{2 Dynamic[100, ImageSizeCache -> {10., {0., 10.}}]}, Automatic}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> {{2 Dynamic[100, ImageSizeCache -> {11., {0., 11.}}]}, Automatic}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> {{2 Dynamic[100, ImageSizeCache -> {12., {0., 12.}}]}, Automatic}]], "Output"], Cell["theirs", "Text"]}]
		];
		rDynPlus = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> {1 + Dynamic[100, ImageSizeCache -> {10., {0., 10.}}]}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> {1 + Dynamic[100, ImageSizeCache -> {11., {0., 11.}}]}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> {1 + Dynamic[100, ImageSizeCache -> {12., {0., 12.}}]}]], "Output"], Cell["theirs", "Text"]}]
		];
		rAssoc = First @ runMerge3Direct[
			Notebook[{Cell["a", "Text"], Cell[BoxData[TemplateBox[<|"b" -> DynamicBox["x", ImageSizeCache -> {10., {0., 10.}}]|>, "T"]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell[BoxData[TemplateBox[<|"b" -> DynamicBox["x", ImageSizeCache -> {11., {0., 11.}}]|>, "T"]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell[BoxData[TemplateBox[<|"b" -> DynamicBox["x", ImageSizeCache -> {12., {0., 12.}}]|>, "T"]], "Output"], Cell["theirs", "Text"]}]
		];
		(* Parsed via heldNotebook so Associations stay non-atomic. *)
		{rNonAtomic, capNonAtomic} = parseAndMerge[
			"Notebook[{Cell[\"a\", \"Text\"], Cell[BoxData[DynamicModuleBox[{}, TemplateBox[<|\"b\" -> DynamicBox[\"x\", ImageSizeCache -> {10., {0., 10.}}], \"k\" :> GraphicsBox[{}, ImageSizeCache -> {9., {0., 9.}}], (Global`nm3NonAtomicHit = 1) -> 2|>, \"T\"]]], \"Output\"], Cell[\"b\", \"Text\"]}]",
			"Notebook[{Cell[\"ours\", \"Text\"], Cell[BoxData[DynamicModuleBox[{}, TemplateBox[<|\"b\" -> DynamicBox[\"x\", ImageSizeCache -> {11., {0., 11.}}], \"k\" :> GraphicsBox[{}, ImageSizeCache -> {9., {0., 9.}}], (Global`nm3NonAtomicHit = 1) -> 2|>, \"T\"]]], \"Output\"], Cell[\"b\", \"Text\"]}]",
			"Notebook[{Cell[\"a\", \"Text\"], Cell[BoxData[DynamicModuleBox[{}, TemplateBox[<|\"b\" -> DynamicBox[\"x\", ImageSizeCache -> {12., {0., 12.}}], \"k\" :> GraphicsBox[{}, ImageSizeCache -> {9., {0., 9.}}], (Global`nm3NonAtomicHit = 1) -> 2|>, \"T\"]]], \"Output\"], Cell[\"theirs\", \"Text\"]}]"
		];
		rFrameLbl = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell["m", "Text", CellFrameLabels -> {{Cell["lbl", ExpressionUUID -> "u0"], None}, {None, None}}], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell["m", "Text", CellFrameLabels -> {{Cell["lbl", ExpressionUUID -> "u1"], None}, {None, None}}], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell["m", "Text", CellFrameLabels -> {{Cell["lbl", ExpressionUUID -> "u2"], None}, {None, None}}], Cell["theirs", "Text"]}]
		];
		rTagGrid = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell["m", "Text", TaggingRules -> {"SeeAlsoGrid" -> GridBox[{{Cell["x", ExpressionUUID -> "u0"]}}]}], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell["m", "Text", TaggingRules -> {"SeeAlsoGrid" -> GridBox[{{Cell["x", ExpressionUUID -> "u1"]}}]}], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell["m", "Text", TaggingRules -> {"SeeAlsoGrid" -> GridBox[{{Cell["x", ExpressionUUID -> "u2"]}}]}], Cell["theirs", "Text"]}]
		];
		rTagAssoc = First @ parseAndMerge[
			"Notebook[{Cell[\"a\", \"Text\"], Cell[\"m\", \"Text\", TaggingRules -> <|\"SeeAlsoGrid\" -> GridBox[{{Cell[\"x\", ExpressionUUID -> \"u0\"]}}]|>], Cell[\"b\", \"Text\"]}]",
			"Notebook[{Cell[\"ours\", \"Text\"], Cell[\"m\", \"Text\", TaggingRules -> <|\"SeeAlsoGrid\" -> GridBox[{{Cell[\"x\", ExpressionUUID -> \"u1\"]}}]|>], Cell[\"b\", \"Text\"]}]",
			"Notebook[{Cell[\"a\", \"Text\"], Cell[\"m\", \"Text\", TaggingRules -> <|\"SeeAlsoGrid\" -> GridBox[{{Cell[\"x\", ExpressionUUID -> \"u2\"]}}]|>], Cell[\"theirs\", \"Text\"]}]"
		];
		{rSa, rTab, rTabLabel, rMenuLabel, rDynOpt, rDynTimes, rDynPlus, rAssoc, rNonAtomic,
			!FreeQ[capNonAtomic, ImageSizeCache -> {9., {0., 9.}}], ValueQ[Global`nm3NonAtomicHit],
			rFrameLbl, rTagGrid, rTagAssoc}
	],
	{"MERGED", "MERGED", "MERGED", "MERGED", "MERGED", "MERGED", "MERGED", "MERGED", "MERGED", True, False, "MERGED", "MERGED", "MERGED"},
	TestID -> "notebook-merge3-strips-cache-and-uuid-in-box-and-cell-data"
]


(* ::Text:: *)
(*purgeBoxes short-circuits subtrees that contain neither ImageSizeCache nor ExpressionUUID, avoiding per-coordinate traversal of large vector graphics.*)


VerificationTest[
	Module[{cell, calls = 0, res},
		cell = With[{pts = Developer`FromPackedArray[RandomReal[1, {500000, 2}]]},
			HoldComplete[Cell[BoxData[GraphicsBox[{LineBox[pts]}, ImageSizeCache -> {100., {50., 50.}}]], "Output"]]
		];
		res = Internal`InheritedBlock[{NotebookMerge3`Private`purgeBoxHeld},
			PrependTo[DownValues[NotebookMerge3`Private`purgeBoxHeld],
				HoldPattern[NotebookMerge3`Private`purgeBoxHeld[___]] /; (calls++; False) :> Null];
			NotebookMerge3`Private`purgeBoxHeld[cell, True]
		];
		{ByteCount[cell] > 10^6, FreeQ[res, ImageSizeCache], 1 < calls < 50}
	],
	{True, True, True},
	TestID -> "notebook-merge3-purge-boxes-fast-on-large-graphics"
]


(* ::Subsection:: *)
(*Cell group state validation*)


(* ::Text:: *)
(*Valid cell group states (Open, Closed, Reverse, Automatic, lists of integers, and Dynamic expressions written by Wolfram's documentation tools) are accepted, while arbitrary expressions in CellGroupData are rejected before invoking the Front End.*)


VerificationTest[
	Module[{rOk, cOk, rDyn, cDyn, rBad1, cBad1, rBad2, cBad2, dynState},
		dynState = HoldComplete[Dynamic[CurrentValue[EvaluationNotebook[], {TaggingRules, "Openers", "NotesSection"}, Closed]]];
		{rOk, cOk} = runMerge3[
			Notebook[{
				Cell[CellGroupData[{Cell["a", "Text"], Cell["b", "Text"]}, Open]],
				Cell[CellGroupData[{Cell["c", "Text"], Cell["d", "Text"]}, Open]]}],
			Notebook[{
				Cell[CellGroupData[{Cell["a", "Text"], Cell["b", "Text"]}, Closed]],
				Cell[CellGroupData[{Cell["c", "Text"], Cell["d", "Text"]}, Open]]}],
			Notebook[{
				Cell[CellGroupData[{Cell["a", "Text"], Cell["b", "Text"]}, Open]],
				Cell[CellGroupData[{Cell["c", "Text"], Cell["d", "Text"]}, {1}]]}]
		];
		{rDyn, cDyn} = runMerge3[
			Notebook[{Cell[CellGroupData[{Cell["h", "Section"], Cell["n1", "Text"], Cell["a", "Text"]},
				Dynamic[CurrentValue[EvaluationNotebook[], {TaggingRules, "Openers", "NotesSection"}, Closed]]]]}],
			Notebook[{Cell[CellGroupData[{Cell["h", "Section"], Cell["n1 ours", "Text"], Cell["a", "Text"]},
				Dynamic[CurrentValue[EvaluationNotebook[], {TaggingRules, "Openers", "NotesSection"}, Closed]]]]}],
			Notebook[{Cell[CellGroupData[{Cell["h", "Section"], Cell["n1", "Text"], Cell["a theirs", "Text"]},
				Dynamic[CurrentValue[EvaluationNotebook[], {TaggingRules, "Openers", "NotesSection"}, Closed]]]]}]
		];
		{rBad1, cBad1} = runMerge3[
			Notebook[{Cell[CellGroupData[{Cell["a", "Text"]}, Open]]}],
			Notebook[{Cell[CellGroupData[{Cell["a", "Text"]}, Open]]}],
			Notebook[{Cell[CellGroupData[{Cell["a", "Text"]}, FrontEnd`FileName[{"a"}, "b.nb"]]]}]
		];
		{rBad2, cBad2} = runMerge3[
			Notebook[{Cell[CellGroupData[{Cell["a", "Text"]}, Open]]}],
			Notebook[{Cell[CellGroupData[{Cell["a", "Text"]}, Open]]}],
			Notebook[{Cell[CellGroupData[{Cell["a", "Text"]}, Rule[a, b]]]}]
		];
		{rOk, Last[cOk], rDyn, Replace[cDyn, HoldComplete[_, g_] :> (HoldComplete @@ g) === dynState],
			rBad1, cBad1, rBad2, cBad2}
	],
	{"MERGED", {Closed, {1}}, "MERGED", True, $Failed, None, $Failed, None},
	TestID -> "notebook-merge3-validates-patched-groups"
]


EndTestSection[]
