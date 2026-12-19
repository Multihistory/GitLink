(* ::Package:: *)

BeginPackage["NotebookMerge3`"];

NotebookMerge3::usage = "NotebookMerge3 is an internal utility.";

Begin["`Private`"];

$ContextPath = Append[DeleteCases[$ContextPath, "NotebookTools`"], "NotebookTools`"];


NotebookMerge3[
	HoldComplete[Notebook[aCells_List, aOpts___]],
	HoldComplete[Notebook[lCells_List, lOpts___]],
	HoldComplete[Notebook[rCells_List, rOpts___]]
] :=
Catch[Module[{
		aOptList, lOptList, rOptList,
		ancestorOpts, leftOpts, rightOpts,
		ancestorCells, leftCells, rightCells,
		ancestorGroups, leftGroups, rightGroups,
		patchedCellIds, allCells, patchedCells,
		patchedOptIds, allOpts, patchedOpts,
		patchedGroupIds, allGroups, patchedGroups},

	aOptList = flattenOptsHeld[HoldComplete[aOpts]];
	lOptList = flattenOptsHeld[HoldComplete[lOpts]];
	rOptList = flattenOptsHeld[HoldComplete[rOpts]];
	If[!AllTrue[aOptList, validHeldOptQ] || !AllTrue[lOptList, validHeldOptQ] || !AllTrue[rOptList, validHeldOptQ],
		Throw[$Failed, "NotebookMerge3Conflict"]
	];

	ancestorOpts = sortOptsHeld @ purgeOptsHeld @ deduplicateOptsHeld[aOptList];
	leftOpts = sortOptsHeld @ deduplicateOptsHeld[lOptList];
	rightOpts = sortOptsHeld @ purgeOptsHeld @ deduplicateOptsHeld[rOptList];

	ancestorCells = purgeBoxHeld[#, True]& /@ flattenCellGroupsHeld[HoldComplete[aCells]];
	leftCells = purgeBoxHeld[#, True]& /@ flattenCellGroupsHeld[HoldComplete[lCells]];
	rightCells = purgeBoxHeld[#, True]& /@ flattenCellGroupsHeld[HoldComplete[rCells]];

	ancestorGroups = cellGroupStatesHeld[HoldComplete[aCells]];
	leftGroups = cellGroupStatesHeld[HoldComplete[lCells]];
	rightGroups = cellGroupStatesHeld[HoldComplete[rCells]];

	{patchedCellIds, allCells} = patchHeldLists[ancestorCells, leftCells, rightCells];
	{patchedOptIds, allOpts} = patchHeldLists[ancestorOpts, leftOpts, rightOpts];
	{patchedGroupIds, allGroups} = patchHeldLists[ancestorGroups, leftGroups, rightGroups];

	If[!MatchQ[patchedCellIds, {___Integer}] || !MatchQ[patchedOptIds, {___Integer}],
		Throw[$Failed, "NotebookMerge3Conflict"]
	];

	patchedCells = allCells[[patchedCellIds]];
	patchedOpts = allOpts[[patchedOptIds]];

	If[!MatchQ[patchedCells, {HoldComplete[_Cell] ...}] ||
			!AllTrue[patchedOpts, validHeldOptQ] ||
			!DuplicateFreeQ[optionNameHeld /@ patchedOpts],
		Throw[$Failed, "NotebookMerge3Conflict"]
	];

	(* Open / close grouping conflicts are easier to resolve *)
	If[!FreeQ[patchedGroupIds, _NotebookTools`NotebookDiffDump`CONFLICT],
		(*Message[NotebookMerge3::groupingautofix];*)
		patchedGroupIds = Replace[patchedGroupIds, {
			NotebookTools`NotebookDiffDump`CONFLICT[reason_, left_List, right_] :> Sequence @@ left,
			NotebookTools`NotebookDiffDump`CONFLICT[reason_, left_, right_] :> Sequence[] }, {1}]
	];

	If[!MatchQ[patchedGroupIds, {___Integer}],
		Throw[$Failed, "NotebookMerge3Conflict"]
	];

	patchedGroups = allGroups[[patchedGroupIds]];
	If[!AllTrue[patchedGroups, validGroupStateHeldQ],
		Throw[$Failed, "NotebookMerge3Conflict"]
	];

	(* Return the string for the merged notebook without evaluating any notebook contents in the kernel. *)
	Replace[{joinHeld[patchedCells], joinHeld[patchedOpts], joinHeld[patchedGroups]}, {
		{HoldComplete[cs___], HoldComplete[os___], HoldComplete[gs___]} :>
			(If[StringQ[#], #, $Failed]&)[UsingFrontEnd[MathLink`CallFrontEnd[
				Unevaluated[FrontEnd`NotebookToString[Notebook[{cs}, os], {gs}]]]]],
		_ :> $Failed
	}]

], "NotebookMerge3Conflict"]

NotebookMerge3[
	a:Notebook[_List, ___],
	l:Notebook[_List, ___],
	r:Notebook[_List, ___]
] := NotebookMerge3[HoldComplete[a], HoldComplete[l], HoldComplete[r]];


splitHeld[h_HoldComplete] := List @@ Map[HoldComplete, h];
joinHeld[hs_List] := Join[HoldComplete[], Sequence @@ hs];

flattenOptsHeld[HoldComplete[]] := {};
flattenOptsHeld[h_HoldComplete] :=
	Join @@ Map[
		Replace[#, {
			HoldComplete[{inner___}] :> flattenOptsHeld[HoldComplete[inner]],
			other_ :> {other}
		}]&,
		splitHeld[h]
	];

validHeldOptQ[HoldComplete[(Rule | RuleDelayed)[_, _]]] := True;
validHeldOptQ[_] := False;

validGroupStateHeldQ[HoldComplete[Open | Closed | Reverse | Automatic | _Dynamic]] := True;
validGroupStateHeldQ[HoldComplete[{ints___}]] :=
	AllTrue[splitHeld[HoldComplete[ints]],
		MatchQ[#, HoldComplete[n_Integer] /; !MatchQ[HoldComplete[n], HoldComplete[_[___]]]]&];
validGroupStateHeldQ[_] := False;

flattenCellHeld[HoldComplete[Cell[CellGroupData[{cs__Cell}, ___], ___]]] :=
	Join @@ Map[flattenCellHeld, splitHeld[HoldComplete[cs]]];
flattenCellHeld[h_HoldComplete] := {h};

flattenCellGroupsHeld[HoldComplete[{cs__Cell}]] :=
	Join @@ Map[flattenCellHeld, splitHeld[HoldComplete[cs]]];
flattenCellGroupsHeld[HoldComplete[{}]] := {};
flattenCellGroupsHeld[HoldComplete[{cs___}]] := splitHeld[HoldComplete[cs]];

cellGroupStatesHeld[HoldComplete[{cs___}]] :=
	Join @@ Prepend[Map[cellGroupStatesHeld, splitHeld[HoldComplete[cs]]], {}];
cellGroupStatesHeld[HoldComplete[Cell[CellGroupData[{cs___}, state_]]]] :=
	Prepend[Join @@ Prepend[Map[cellGroupStatesHeld, splitHeld[HoldComplete[cs]]], {}], HoldComplete[state]];
cellGroupStatesHeld[_] := {};

(* Diff and patch held lists using opaque integer IDs so NotebookTools never touches notebook expressions. *)
patchHeldLists[{}, {}, {}] := {{}, {}};
patchHeldLists[ancestor_List, left_List, right_List] :=
	Module[{all, ids, aIds, lIds, rIds, patched},
		all = DeleteDuplicates[Join[ancestor, left, right]];
		ids = AssociationThread[all -> Range[Length[all]]];
		{aIds, lIds, rIds} = Map[Lookup[ids, #]&, {ancestor, left, right}];
		patched = ApplyPatch[aIds, MultiAlignmentPatch[aIds, lIds, rIds]];
		{patched, all}
	];


$hasUpEvaluationsSafeQ = MemberQ[Attributes[System`Private`HasUpEvaluationsQ], HoldAllComplete];

heldSymbolName[HoldComplete[s_Symbol]] /; $hasUpEvaluationsSafeQ && !TrueQ[System`Private`HasUpEvaluationsQ[s]] :=
	SymbolName[Unevaluated[s]];
heldSymbolName[HoldComplete[s_Symbol]] :=
	Internal`InheritedBlock[{SymbolName},
		Unprotect[SymbolName];
		SetAttributes[SymbolName, HoldAllComplete];
		SymbolName[s]
	];

optionNameHeld[HoldComplete[(Rule | RuleDelayed)[lhs_Symbol, _]]] /; !MatchQ[HoldComplete[lhs], HoldComplete[_[___]]] :=
	With[{pair = If[$hasUpEvaluationsSafeQ && !TrueQ[System`Private`HasUpEvaluationsQ[lhs]],
			{Context[Unevaluated[lhs]], SymbolName[Unevaluated[lhs]]},
			Internal`InheritedBlock[{Context, SymbolName},
				Unprotect[Context, SymbolName];
				SetAttributes[{Context, SymbolName}, HoldAllComplete];
				{Context[lhs], SymbolName[lhs]}
			]]},
		If[First[pair] === "System`", Last[pair], First[pair] <> Last[pair]]
	];
optionNameHeld[HoldComplete[(Rule | RuleDelayed)[lhs_String, _]]] /; !MatchQ[HoldComplete[lhs], HoldComplete[_[___]]] := lhs;
optionNameHeld[HoldComplete[(Rule | RuleDelayed)[lhs_, _]]] := HoldComplete[lhs];

SetAttributes[optionName, HoldAllComplete];
optionName[r_] := optionNameHeld[HoldComplete[r]];

combineOptionGroupHeld[name:("ScrollingOptions" | "PrintingOptions"),
		rules:{HoldComplete[Rule[_, {((Rule | RuleDelayed)[_, _]) ...}]] ..}] /; Length[rules] > 1 :=
	With[{head = If[name === "ScrollingOptions", ScrollingOptions, PrintingOptions]},
		Replace[
			joinHeld[DeleteDuplicatesBy[
				splitHeld[Join @@ Replace[joinHeld[rules], Rule[_, {sub___}] :> HoldComplete[sub], {1}]],
				optionNameHeld
			]],
			HoldComplete[items___] :> HoldComplete[Rule[head, {items}]]
		]
	];
combineOptionGroupHeld[_, rules_List] := First[rules];

(* Keep only the first effective rule for duplicate notebook options, while combining duplicate
   ScrollingOptions and PrintingOptions sub-option lists (keeping the first rule per sub-option, without
   evaluating sub-option rules). *)
deduplicateOptsHeld[opts:{___HoldComplete}] :=
	KeyValueMap[combineOptionGroupHeld, GroupBy[opts, optionNameHeld]];

sortOptsHeld[opts:{___HoldComplete}] :=
	SortBy[opts, {optionNameHeld}];

(* Purge ephemeral notebook/stylesheet options only at notebook option positions, keeping everything in HoldComplete. *)
purgeHeldOpts[HoldComplete[]] := HoldComplete[];
purgeHeldOpts[held_HoldComplete] :=
	Join @@ Map[
		Replace[#, {
			HoldComplete[(Rule | RuleDelayed)[WindowMargins | WindowSize | FrontEndVersion, _]] :> HoldComplete[],
			HoldComplete[(r:(Rule | RuleDelayed))[StyleDefinitions, Notebook[cells_List, styleOpts___]]] :>
				Replace[purgeHeldOpts[HoldComplete[styleOpts]],
					HoldComplete[cleaned___] :> HoldComplete[r[StyleDefinitions, Notebook[cells, cleaned]]]],
			other_ :> other
		}]&,
		splitHeld[held]
	];

purgeOptsHeld[opts:{___HoldComplete}] :=
	splitHeld[purgeHeldOpts[joinHeld[opts]]];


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

(* Recurse into both sides of immediate Rules and the display-label LHS of RuleDelayed (e.g. ActionMenuBox);
   never enter RuleDelayed RHS, Function, HoldComplete, or Dynamic's held first argument. *)
purgeBoxHeld[HoldComplete[Rule[lhs_, rhs_]], cacheQ_] :=
	Replace[{purgeBoxHeld[HoldComplete[lhs], cacheQ], purgeBoxHeld[HoldComplete[rhs], cacheQ]},
		{HoldComplete[l_], HoldComplete[r_]} :> HoldComplete[Rule[l, r]]];

purgeBoxHeld[HoldComplete[RuleDelayed[lhs_, rhs_]], cacheQ_] :=
	Replace[purgeBoxHeld[HoldComplete[lhs], cacheQ],
		HoldComplete[l_] :> HoldComplete[RuleDelayed[l, rhs]]];

purgeBoxHeld[HoldComplete[Dynamic[expr_, mid___, opts:((_Rule | _RuleDelayed)..)]], cacheQ_] :=
	Replace[stripBoxOpts[HoldComplete[opts], cacheQ],
		HoldComplete[o___] :> HoldComplete[Dynamic[expr, mid, o]]];

(* Atomic Association values (e.g. TemplateBox arguments): use Normal so RuleDelayed entries are never evaluated. *)
purgeBoxHeld[HoldComplete[a_Association], cacheQ_] /; AssociationQ[Unevaluated[a]] :=
	Replace[purgeBoxHeld[HoldComplete @@ {Normal[a]}, cacheQ],
		HoldComplete[rules_List] :> HoldComplete @@ {Association[rules]}];

(* Non-atomic Association expressions (as parsed in HoldComplete by heldNotebook). *)
purgeBoxHeld[HoldComplete[a:Association[elems___]], cacheQ_] /; !AssociationQ[Unevaluated[a]] :=
	Replace[purgeHeldArgs[HoldComplete[elems], cacheQ],
		HoldComplete[e___] :> HoldComplete[Association[e]]];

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

(* Structural containers and arithmetic wrappers (e.g. 2 Dynamic[..., ImageSizeCache -> ...]):
   recurse into elements without deleting rules. *)
purgeBoxHeld[HoldComplete[List[elems___]], cacheQ_] :=
	Replace[purgeHeldArgs[HoldComplete[elems], cacheQ],
		HoldComplete[e___] :> HoldComplete[{e}]];

purgeBoxHeld[HoldComplete[(h:(Times | Plus))[elems___]], cacheQ_] :=
	Replace[purgeHeldArgs[HoldComplete[elems], cacheQ],
		HoldComplete[e___] :> HoldComplete[h[e]]];

purgeBoxHeld[HoldComplete[(h:(BoxData | TextData))[arg_]], cacheQ_] :=
	Replace[purgeBoxHeld[HoldComplete[arg], cacheQ],
		HoldComplete[a_] :> HoldComplete[h[a]]];

purgeBoxHeld[HoldComplete[CellGroupData[cells_List, state_]], cacheQ_] :=
	Replace[purgeBoxHeld[HoldComplete[cells], cacheQ],
		HoldComplete[c_] :> HoldComplete[CellGroupData[c, state]]];

(* Generic *Box heads: recurse into non-option args and strip ImageSizeCache only from trailing options. *)
purgeBoxHeld[HoldComplete[h_Symbol[arg1_, mid___, opts:((_Rule | _RuleDelayed)...)]], cacheQ_] /;
		!MatchQ[HoldComplete[h], HoldComplete[_[___]]] &&
		StringEndsQ[heldSymbolName[HoldComplete[h]], "Box"] :=
	Replace[{purgeHeldArgs[HoldComplete[arg1, mid], cacheQ], stripBoxOpts[HoldComplete[opts], cacheQ]},
		{HoldComplete[a___], HoldComplete[o___]} :> HoldComplete[h[a, o]]];

purgeBoxHeld[expr_HoldComplete, _] := expr;

purgeBoxes[cells_List] :=
	Replace[purgeBoxHeld[HoldComplete[#], True], HoldComplete[c_] :> c]& /@ cells;


End[];
EndPackage[];
