(* ::Package:: *)

BeginPackage["NotebookMerge3`"];

NotebookMerge3::usage = "NotebookMerge3 is an internal utility.";

Begin["`Private`"];

$ContextPath = Append[DeleteCases[$ContextPath, "NotebookTools`"], "NotebookTools`"];


NotebookMerge3[
	Notebook[aCells_List, aOpts___],
	Notebook[lCells_List, lOpts___],
	Notebook[rCells_List, rOpts___]
]:=
Catch[Module[{
		ancestorOpts,leftOpts,rightOpts,
		ancestorCells,leftCells,rightCells,
		ancestorGroups,leftGroups,rightGroups,
		patchedCells,patchedOpts,patchedGroups},

	If[!MatchQ[{aOpts}, OptionsPattern[]] || !MatchQ[{lOpts}, OptionsPattern[]] || !MatchQ[{rOpts}, OptionsPattern[]],
		Throw[$Failed, "NotebookMerge3Conflict"]
	];

	ancestorOpts = sortOpts @ purgeOpts @ deduplicateOpts[{aOpts}];
	leftOpts = sortOpts @ deduplicateOpts[{lOpts}];
	rightOpts = sortOpts @ purgeOpts @ deduplicateOpts[{rOpts}];

	ancestorCells = purgeBoxes @ FlattenCellGroups[aCells];
	leftCells = purgeBoxes @ FlattenCellGroups[lCells];
	rightCells = purgeBoxes @ FlattenCellGroups[rCells];

	ancestorGroups = cellGroupStates[aCells];
	leftGroups = cellGroupStates[lCells];
	rightGroups = cellGroupStates[rCells];

	patchedCells = ApplyPatch[ancestorCells, MultiAlignmentPatch[ancestorCells, leftCells, rightCells]];
	patchedOpts = ApplyPatch[ancestorOpts, MultiAlignmentPatch[ancestorOpts, leftOpts, rightOpts]];
	patchedGroups = ApplyPatch[ancestorGroups, MultiAlignmentPatch[ancestorGroups, leftGroups, rightGroups]];

	If[!MatchQ[patchedCells, {___Cell}] || !MatchQ[patchedOpts, OptionsPattern[]] ||
			Length[deduplicateOpts[patchedOpts]] =!= Length[Flatten[patchedOpts]],
		Throw[$Failed, "NotebookMerge3Conflict"]
	];

	(* Open / close grouping conflicts are easier to resolve *)
	If[!FreeQ[patchedGroups, _NotebookTools`NotebookDiffDump`CONFLICT],
		(*Message[NotebookMerge3::groupingautofix];*)
		patchedGroups = Replace[patchedGroups, {
			NotebookTools`NotebookDiffDump`CONFLICT[reason_, left_List, right_] :> Sequence @@ left,
			NotebookTools`NotebookDiffDump`CONFLICT[reason_, left_, right_] :> Sequence[] }, {1}]
	];

	If[!MatchQ[patchedGroups, {(Open | Closed | Reverse | Automatic | {(_Integer?IntegerQ) ...} | _Dynamic) ...}],
		Throw[$Failed, "NotebookMerge3Conflict"]
	];

	(* return the string for the merged notebook *)
	If[StringQ[#], #, $Failed]& @ UsingFrontEnd[MathLink`CallFrontEnd[
		FrontEnd`NotebookToString[Notebook[patchedCells, Sequence @@ patchedOpts], patchedGroups]]]

], "NotebookMerge3Conflict"]


optionName[(Rule | RuleDelayed)[lhs_Symbol, _]] /; !MatchQ[HoldComplete[lhs], HoldComplete[_[___]]] :=
	With[{ctx = Context[Unevaluated[lhs]], name = SymbolName[Unevaluated[lhs]]},
		If[ctx === "System`", name, ctx <> name]
	];
optionName[(Rule | RuleDelayed)[lhs_String, _]] /; !MatchQ[HoldComplete[lhs], HoldComplete[_[___]]] := lhs;
optionName[(Rule | RuleDelayed)[lhs_, _]] := HoldComplete[lhs];

combineOptionGroup["ScrollingOptions", rules:{Rule[_, {(_Rule | _RuleDelayed) ...}] ..}] /; Length[rules] > 1 :=
	Replace[
		DeleteDuplicatesBy[
			List @@ Join @@ Replace[HoldComplete @@ rules, Rule[_, {sub___}] :> HoldComplete[sub], {1}],
			optionName
		],
		{items___} :> Rule[ScrollingOptions, {items}]
	];
combineOptionGroup[_, rules_List] := First[rules];

(* Keep only the first effective rule for each option name, matching Front End / OptionValue semantics,
   while combining duplicate ScrollingOptions sub-option lists (keeping the first rule per sub-option). *)
deduplicateOpts[opts_List] :=
	KeyValueMap[combineOptionGroup, GroupBy[Flatten[opts], optionName]];

sortOpts[opts_List] :=
	SortBy[opts, {optionName}];

(* Purge ephemeral notebook/stylesheet options only at notebook option positions, keeping held RHSs unevaluated. *)
purgeHeldOpts[held_HoldComplete] :=
	Replace[
		DeleteCases[held, (Rule | RuleDelayed)[WindowMargins | WindowSize | FrontEndVersion, _], {1}],
		(r:(Rule | RuleDelayed))[StyleDefinitions, Notebook[cells_List, styleOpts___]] :>
			Replace[purgeHeldOpts[HoldComplete[styleOpts]],
				HoldComplete[cleaned___] :> r[StyleDefinitions, Notebook[cells, cleaned]]],
		{1}
	];

purgeOpts[opts_List] :=
	List @@ purgeHeldOpts[HoldComplete @@ opts];


purgeOptValues[HoldComplete[], _] := HoldComplete[];
purgeOptValues[held_HoldComplete, cacheQ_] :=
	Join @@ Map[
		Replace[#, {
			HoldComplete[Rule[name_, value_]] :>
				Replace[purgeBoxHeld[HoldComplete[value], cacheQ],
					HoldComplete[v_] :> HoldComplete[Rule[name, v]]],
			other_ :> other
		}]&,
		List @@ Map[HoldComplete, held]
	];

stripBoxOpts[held_HoldComplete, True] :=
	purgeOptValues[DeleteCases[held, (Rule | RuleDelayed)[ImageSizeCache, _], {1}], True];
stripBoxOpts[held_HoldComplete, False] :=
	purgeOptValues[held, False];

stripCellOpts[held_HoldComplete, True] :=
	purgeOptValues[DeleteCases[held, (Rule | RuleDelayed)[ExpressionUUID | ImageSizeCache, _], {1}], True];
stripCellOpts[held_HoldComplete, False] :=
	purgeOptValues[DeleteCases[held, (Rule | RuleDelayed)[ExpressionUUID, _], {1}], False];

purgeHeldArgs[HoldComplete[], _] := HoldComplete[];
purgeHeldArgs[HoldComplete[args__], cacheQ_] :=
	Join @@ Map[purgeBoxHeld[#, cacheQ]&, List @@ Map[HoldComplete, HoldComplete[args]]];

(* Fast short-circuit: skip subtrees (such as large graphics coordinate lists) containing neither target option. *)
purgeBoxHeld[expr_HoldComplete, _] /; FreeQ[expr, ImageSizeCache | ExpressionUUID] := expr;

(* Recurse into immediate Rule RHSs (e.g. PaneSelectorBox/TogglerBox/TabViewBox cases and box/Cell option values);
   never enter RuleDelayed, Function, HoldComplete, or Dynamic's held first argument. *)
purgeBoxHeld[HoldComplete[Rule[lhs_, rhs_]], cacheQ_] :=
	Replace[purgeBoxHeld[HoldComplete[rhs], cacheQ],
		HoldComplete[r_] :> HoldComplete[Rule[lhs, r]]];

purgeBoxHeld[HoldComplete[Dynamic[expr_, mid___, opts:((_Rule | _RuleDelayed)..)]], cacheQ_] :=
	Replace[stripBoxOpts[HoldComplete[opts], cacheQ],
		HoldComplete[o___] :> HoldComplete[Dynamic[expr, mid, o]]];

(* Atomic Association values (e.g. TemplateBox arguments): use Normal so RuleDelayed entries are never evaluated. *)
purgeBoxHeld[HoldComplete[a_Association], cacheQ_] /; AssociationQ[Unevaluated[a]] :=
	Replace[purgeBoxHeld[HoldComplete @@ {Normal[a]}, cacheQ],
		HoldComplete[rules_List] :> HoldComplete @@ {Association[rules]}];

purgeBoxHeld[expr:HoldComplete[_RuleDelayed | _Dynamic | _Function | _HoldComplete], _] := expr;

(* Purge ExpressionUUID and (on non-StyleData cells) ImageSizeCache only from trailing Cell options. *)
purgeBoxHeld[HoldComplete[Cell[content_, mid___, opts:((_Rule | _RuleDelayed)...)]], cacheQ_] :=
	With[{cellCacheQ = cacheQ && !MatchQ[HoldComplete[content], HoldComplete[_StyleData]]},
		Replace[{purgeBoxHeld[HoldComplete[content], cellCacheQ], stripCellOpts[HoldComplete[opts], cellCacheQ]},
			{HoldComplete[c_], HoldComplete[o___]} :> HoldComplete[Cell[c, mid, o]]]
	];

(* Boxes with held code/expression arguments: never descend into held code args or shift positional args. *)
purgeBoxHeld[HoldComplete[(h:(DynamicBox | TableViewBox))[arg1_, mid___, opts:((_Rule | _RuleDelayed)...)]], cacheQ_] :=
	Replace[stripBoxOpts[HoldComplete[opts], cacheQ],
		HoldComplete[o___] :> HoldComplete[h[arg1, mid, o]]];

purgeBoxHeld[HoldComplete[DynamicModuleBox[vars_, body_, mid___, opts:((_Rule | _RuleDelayed)...)]], cacheQ_] :=
	Replace[{purgeBoxHeld[HoldComplete[body], cacheQ], stripBoxOpts[HoldComplete[opts], cacheQ]},
		{HoldComplete[b_], HoldComplete[o___]} :> HoldComplete[DynamicModuleBox[vars, b, mid, o]]];

purgeBoxHeld[HoldComplete[(h:(DynamicWrapperBox | InterpretationBox))[boxes_, expr_, mid___, opts:((_Rule | _RuleDelayed)...)]], cacheQ_] :=
	Replace[{purgeBoxHeld[HoldComplete[boxes], cacheQ], stripBoxOpts[HoldComplete[opts], cacheQ]},
		{HoldComplete[b_], HoldComplete[o___]} :> HoldComplete[h[b, expr, mid, o]]];

(* TagBox / TemplateBox: arg 1 is display content/args, arg 2 is tag, trailing args are options. *)
purgeBoxHeld[HoldComplete[(h:(TagBox | TemplateBox))[arg1_, tag_, mid___, opts:((_Rule | _RuleDelayed)...)]], cacheQ_] :=
	Replace[{purgeBoxHeld[HoldComplete[arg1], cacheQ], stripBoxOpts[HoldComplete[opts], cacheQ]},
		{HoldComplete[a1_], HoldComplete[o___]} :> HoldComplete[h[a1, tag, mid, o]]];

(* Prevent malformed invocations of the above boxes from falling through to the generic *Box rule. *)
purgeBoxHeld[expr:HoldComplete[(_DynamicBox | _TableViewBox | _DynamicModuleBox | _DynamicWrapperBox | _InterpretationBox | _TagBox | _TemplateBox)], _] := expr;

(* Structural containers: recurse into elements without deleting rules. *)
purgeBoxHeld[HoldComplete[List[elems___]], cacheQ_] :=
	Replace[purgeHeldArgs[HoldComplete[elems], cacheQ],
		HoldComplete[e___] :> HoldComplete[{e}]];

purgeBoxHeld[HoldComplete[(h:(BoxData | TextData))[arg_]], cacheQ_] :=
	Replace[purgeBoxHeld[HoldComplete[arg], cacheQ],
		HoldComplete[a_] :> HoldComplete[h[a]]];

purgeBoxHeld[HoldComplete[CellGroupData[cells_List, state_]], cacheQ_] :=
	Replace[purgeBoxHeld[HoldComplete[cells], cacheQ],
		HoldComplete[c_] :> HoldComplete[CellGroupData[c, state]]];

(* Generic *Box heads: recurse into non-option args and strip ImageSizeCache only from trailing options. *)
purgeBoxHeld[HoldComplete[h_Symbol[arg1_, mid___, opts:((_Rule | _RuleDelayed)...)]], cacheQ_] /;
		!MatchQ[HoldComplete[h], HoldComplete[_[___]]] &&
		StringEndsQ[SymbolName[Unevaluated[h]], "Box"] :=
	Replace[{purgeHeldArgs[HoldComplete[arg1, mid], cacheQ], stripBoxOpts[HoldComplete[opts], cacheQ]},
		{HoldComplete[a___], HoldComplete[o___]} :> HoldComplete[h[a, o]]];

purgeBoxHeld[expr_HoldComplete, _] := expr;

purgeBoxes[cells_List] :=
	Replace[purgeBoxHeld[HoldComplete[#], True], HoldComplete[c_] :> c]& /@ cells;


cellGroupStates[list_List] := cellGroupStates /@ list;
cellGroupStates[Cell[CellGroupData[list_List, state_]]] := Sequence[state, Sequence @@ cellGroupStates /@ list]
cellGroupStates[other_] := Sequence[]

(*CellGroupStates[Notebook[cells_List, ___]] := cellGroupStates[cells]*)


End[];
EndPackage[];
