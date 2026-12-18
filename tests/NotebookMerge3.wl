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
(*Conflicting changes to the same option name across branches (including Rule vs RuleDelayed or differing values) fail cleanly rather than producing duplicate options.*)


VerificationTest[
	Module[{r1, c1, r2, c2},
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
		{r1, c1, r2, c2}
	],
	{$Failed, None, $Failed, None},
	TestID -> "notebook-merge3-conflicting-same-option-fails"
]


(* ::Text:: *)
(*Invalid option lists such as WindowSize -> Sequence[] still fail cleanly.*)


VerificationTest[
	First @ runMerge3[
		Notebook[{Cell["a", "Text"]}, WindowSize -> Sequence[]],
		Notebook[{Cell["a", "Text"]}, WindowSize -> {800, 600}],
		Notebook[{Cell["a", "Text"]}, WindowSize -> {800, 600}]
	],
	$Failed,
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
				Cell["c", "Text", CellDynamicExpression :> (ImageSizeCache -> {45, 46}; ExpressionUUID -> "keep")]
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
				Cell["c", "Text", CellDynamicExpression :> (ImageSizeCache -> {45, 46}; ExpressionUUID -> "keep")]
			}
		];
		{cleaned, ValueQ[Global`nm3PurgeBoxHit]}
	],
	{True, False},
	TestID -> "notebook-merge3-scoped-purge-boxes"
]


(* ::Subsection:: *)
(*Cell group state validation*)


(* ::Text:: *)
(*Valid cell group states (Open, Closed, Reverse, Automatic, and lists of integers) are accepted, while arbitrary expressions in CellGroupData are rejected before invoking the Front End.*)


VerificationTest[
	Module[{rOk, cOk, rBad1, cBad1, rBad2, cBad2},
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
		{rOk, Last[cOk], rBad1, cBad1, rBad2, cBad2}
	],
	{"MERGED", {Closed, {1}}, $Failed, None, $Failed, None},
	TestID -> "notebook-merge3-validates-patched-groups"
]


EndTestSection[]
