(* ::Package:: *)

(* Tests for NotebookMerge3 option deduplication/sorting, scoped purging, and group-state validation. *)

BeginTestSection["NotebookMerge3"]


Needs["GitLink`"];

(* Captures the Notebook and group states passed to FrontEnd`NotebookToString without requiring a live Front End. *)
SetAttributes[runMerge3, HoldAllComplete];
runMerge3[a_, l_, r_] :=
	Module[{captured = None, result},
		result = GitLink`Private`StandardNotebookBlock[
			Block[{UsingFrontEnd = Identity,
					MathLink`CallFrontEnd = Function[expr,
						Replace[expr, FrontEnd`NotebookToString[nb_, groups_] :> (
							captured = HoldComplete[nb, groups];
							"MERGED"
						)]]},
				NotebookMerge3`NotebookMerge3[a, l, r]
			]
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
(*Duplicate ScrollingOptions sub-option lists are combined (keeping the first setting per sub-option, as the Front End does), while duplicate NotebookEventActions and TaggingRules keep only the first rule.*)


VerificationTest[
	Module[{res, cap},
		ClearAll[Global`nm3ScrollHit];
		{res, cap} = runMerge3[
			Notebook[{Cell["a", "Text"], Cell["b", "Text"]},
				ScrollingOptions -> {"VerticalScrollRange" -> Fit},
				ScrollingOptions -> {"HorizontalScrollRange" -> 500, "VerticalScrollRange" -> 100},
				NotebookEventActions -> {},
				NotebookEventActions -> {"WindowClose" :> (Global`nm3ScrollHit = 1)},
				TaggingRules -> {"k" -> 1},
				TaggingRules -> {"k2" -> 2}],
			Notebook[{Cell["ours", "Text"], Cell["b", "Text"]},
				ScrollingOptions -> {"VerticalScrollRange" -> Fit},
				ScrollingOptions -> {"HorizontalScrollRange" -> 500, "VerticalScrollRange" -> 100},
				NotebookEventActions -> {},
				NotebookEventActions -> {"WindowClose" :> (Global`nm3ScrollHit = 2)},
				TaggingRules -> {"k" -> 1},
				TaggingRules -> {"k2" -> 2}],
			Notebook[{Cell["a", "Text"], Cell["theirs", "Text"]},
				ScrollingOptions -> {"VerticalScrollRange" -> Fit},
				ScrollingOptions -> {"HorizontalScrollRange" -> 500, "VerticalScrollRange" -> 100},
				NotebookEventActions -> {},
				NotebookEventActions -> {"WindowClose" :> (Global`nm3ScrollHit = 3)},
				TaggingRules -> {"k" -> 1},
				TaggingRules -> {"k2" -> 2}]
		];
		{res,
			cap === HoldComplete[
				Notebook[{Cell["ours", "Text"], Cell["theirs", "Text"]},
					NotebookEventActions -> {},
					ScrollingOptions -> {"VerticalScrollRange" -> Fit, "HorizontalScrollRange" -> 500},
					TaggingRules -> {"k" -> 1}],
				{}],
			ValueQ[Global`nm3ScrollHit]}
	],
	{"MERGED", True, False},
	TestID -> "notebook-merge3-combines-scrolling-options-and-keeps-first-for-others"
]


(* ::Text:: *)
(*Regression tests: invalid input option lists (including WindowSize -> Sequence[] and non-option arguments that one branch deletes) fail cleanly up front.*)


VerificationTest[
	{
		First @ runMerge3[
			Notebook[{Cell["a", "Text"]}, WindowSize -> Sequence[]],
			Notebook[{Cell["a", "Text"]}, WindowSize -> {800, 600}],
			Notebook[{Cell["a", "Text"]}, WindowSize -> {800, 600}]
		],
		First @ runMerge3[
			Notebook[{Cell["a", "Text"]}, Background -> White, "notAnOption"],
			Notebook[{Cell["a", "Text"]}, Background -> White, "notAnOption"],
			Notebook[{Cell["a", "Text"]}, Background -> White]
		]
	},
	{$Failed, $Failed},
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
	Module[{cleaned},
		ClearAll[Global`nm3PurgeBoxHit];
		cleaned = GitLink`Private`StandardNotebookBlock[
			NotebookMerge3`Private`purgeBoxes[{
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
				Cell[BoxData[ActionMenuBox["m", {"a" :> (ImageSizeCache -> {41, 42})},
					ImageSizeCache -> {43, 44}]], "Output"],
				Cell["c", "Text", CellDynamicExpression :> (ImageSizeCache -> {45, 46}; ExpressionUUID -> "keep")],
				Cell[BoxData[DynamicModuleBox[{GridBox[{{Cell["x", ExpressionUUID -> "u"]}}]}]], "Output"],
				Cell[BoxData[TemplateBox[<|"box" -> DynamicBox["x", ImageSizeCache -> {47, 48}],
					"code" :> (Global`nm3PurgeBoxHit = 7; ImageSizeCache -> {49, 50})|>, "Tag"]], "Output"],
				Cell[BoxData[Dynamic[Global`nm3PurgeBoxHit = 8, ImageSizeCache -> {51, 52}]], "Output"]
			}] === {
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
				Cell[BoxData[ActionMenuBox["m", {"a" :> (ImageSizeCache -> {41, 42})}]], "Output"],
				Cell["c", "Text", CellDynamicExpression :> (ImageSizeCache -> {45, 46}; ExpressionUUID -> "keep")],
				Cell[BoxData[DynamicModuleBox[{GridBox[{{Cell["x", ExpressionUUID -> "u"]}}]}]], "Output"],
				Cell[BoxData[TemplateBox[<|"box" -> DynamicBox["x"],
					"code" :> (Global`nm3PurgeBoxHit = 7; ImageSizeCache -> {49, 50})|>, "Tag"]], "Output"],
				Cell[BoxData[Dynamic[Global`nm3PurgeBoxHit = 8]], "Output"]
			}
		];
		{cleaned, ValueQ[Global`nm3PurgeBoxHit]}
	],
	{True, False},
	TestID -> "notebook-merge3-scoped-purge-boxes"
]


(* ::Text:: *)
(*Machine-dependent ImageSizeCache inside summary-box PaneSelectorBox openers (e.g. SparseArray), TabViewBox rules, Dynamic trailing options, and TemplateBox associations, as well as ExpressionUUID on inline cells inside CellFrameLabels and TaggingRules, are still stripped so differing caches/UUIDs do not cause spurious merge conflicts.*)


VerificationTest[
	Module[{sa, mkSaNb, rSa, rTab, rDynOpt, rAssoc, rFrameLbl, rTagGrid},
		sa = ToBoxes[SparseArray[{1 -> 1}, 10]];
		mkSaNb[first_, cache_, last_] :=
			Notebook[{
				Cell[first, "Text"],
				Cell[BoxData[sa /. DynamicBox[expr_, opts___] :>
					DynamicBox[expr, ImageSizeCache -> {cache, {0., cache}}, opts]], "Output"],
				Cell[last, "Text"]}];
		rSa = First @ runMerge3[
			mkSaNb["a", 10., "b"],
			mkSaNb["ours", 12., "b"],
			mkSaNb["a", 14., "theirs"]];
		rTab = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell[BoxData[TabViewBox[{1 -> DynamicBox["x", ImageSizeCache -> {10., {0., 10.}}]}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell[BoxData[TabViewBox[{1 -> DynamicBox["x", ImageSizeCache -> {11., {0., 11.}}]}]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell[BoxData[TabViewBox[{1 -> DynamicBox["x", ImageSizeCache -> {12., {0., 12.}}]}]], "Output"], Cell["theirs", "Text"]}]
		];
		rDynOpt = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> Dynamic[100, ImageSizeCache -> {10., {0., 10.}}]]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> Dynamic[100, ImageSizeCache -> {11., {0., 11.}}]]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell[BoxData[GraphicsBox[{}, ImageSize -> Dynamic[100, ImageSizeCache -> {12., {0., 12.}}]]], "Output"], Cell["theirs", "Text"]}]
		];
		rAssoc = First @ runMerge3[
			Notebook[{Cell["a", "Text"], Cell[BoxData[TemplateBox[<|"b" -> DynamicBox["x", ImageSizeCache -> {10., {0., 10.}}]|>, "T"]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["ours", "Text"], Cell[BoxData[TemplateBox[<|"b" -> DynamicBox["x", ImageSizeCache -> {11., {0., 11.}}]|>, "T"]], "Output"], Cell["b", "Text"]}],
			Notebook[{Cell["a", "Text"], Cell[BoxData[TemplateBox[<|"b" -> DynamicBox["x", ImageSizeCache -> {12., {0., 12.}}]|>, "T"]], "Output"], Cell["theirs", "Text"]}]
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
		{rSa, rTab, rDynOpt, rAssoc, rFrameLbl, rTagGrid}
	],
	{"MERGED", "MERGED", "MERGED", "MERGED", "MERGED", "MERGED"},
	TestID -> "notebook-merge3-strips-cache-and-uuid-in-box-and-cell-data"
]


(* ::Text:: *)
(*purgeBoxes short-circuits subtrees that contain neither ImageSizeCache nor ExpressionUUID, keeping large vector graphics fast.*)


VerificationTest[
	Module[{pts = Developer`FromPackedArray[RandomReal[1, {50000, 2}]], cell, time, res},
		cell = Cell[BoxData[GraphicsBox[{LineBox[pts]}, ImageSizeCache -> {100., {50., 50.}}]], "Output"];
		{time, res} = AbsoluteTiming[GitLink`Private`StandardNotebookBlock[
			NotebookMerge3`Private`purgeBoxes[{cell}]]];
		{FreeQ[res, ImageSizeCache], time < 2}
	],
	{True, True},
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
