(* ::Package:: *)

(* Tests of the Wolfram Language side of GitLink (GitLink/Kernel), mostly regression tests for its fixes. *)

BeginTestSection["Kernel"]


Needs["GitLink`"];
$TestRepos = FileNameJoin[{If[StringQ[$GitLinkTestDirectory], $GitLinkTestDirectory, NotebookDirectory[]], "repos"}];
$KernelTestDirectory = FileNameJoin[{$TemporaryDirectory, "wolfram-language-kernel-tests"}];
Quiet[DeleteDirectory[$KernelTestDirectory, DeleteContents->True]];
CreateDirectory[$KernelTestDirectory];

kernelTestPath[name_String] := FileNameJoin[{$KernelTestDirectory, name}];
kernelTestClone[name_String, opts___] :=
	GitClone[FileNameJoin[{$TestRepos, "testrepo", ".gitted"}], kernelTestPath[name], opts];
(* Creates a commit with the given files, without using the index or working tree. *)
kernelTestCommit[repo_GitRepo, files_Association, parents_List, message_String] :=
	GitCommit[repo, message,
		GitWriteTree[KeyValueMap[<|"Object" -> GitWriteBlob[repo, #2], "Name" -> #1, "FileMode" -> "Blob"|>&, files]],
		parents];
(* A tree with one more file than the tree of the given commit. *)
kernelTestTreeWithFile[repo_GitRepo, commit_String, name_String, contents_String] :=
	GitWriteTree[Append[GitExpandTree[ToGitObject[repo, commit]],
		<|"Object" -> GitWriteBlob[repo, contents], "Name" -> name, "FileMode" -> "Blob"|>]];
(* A repo whose branches "ours" and "theirs" change special.txt in conflicting ways. *)
kernelTestConflictRepo[name_String] :=
	Module[{repo = GitInit[kernelTestPath[name]], base},
		base = kernelTestCommit[repo, <|"special.txt" -> "base\n"|>, {}, "base"];
		GitCreateBranch[repo, "ours", kernelTestCommit[repo, <|"special.txt" -> "ours\n"|>, {base}, "ours"]];
		GitCreateBranch[repo, "theirs", kernelTestCommit[repo, <|"special.txt" -> "theirs\n"|>, {base}, "theirs"]];
		repo
	];
kernelTestMergedFile[repo_GitRepo, conflictFunctions_] :=
	Module[{merge = GitMerge[repo, {"ours", "theirs"}, None, "CommitMessage" -> "merge",
			"ConflictFunctions" -> conflictFunctions]},
		If[MatchQ[merge, _GitObject], GitReadBlob[GitFileBlob[repo, merge, "special.txt"]], merge]
	];


(* ::Subsection:: *)
(*Commits*)


(* ::Text:: *)
(*libgit2 creates HEAD from init.defaultBranch, so the first commit must go to the branch HEAD names, rather than to master. Writing HEAD reproduces what GitInit does with init.defaultBranch = main.*)


VerificationTest[
	Module[{dir = kernelTestPath["unborn-main"], repo, c1, c2, result},
		repo = GitInit[dir];
		Export[FileNameJoin[{dir, ".git", "HEAD"}], "ref: refs/heads/main\n", "String"];
		Export[FileNameJoin[{dir, "file.txt"}], "1", "Text"];
		GitAdd[repo, "file.txt"];
		c1 = GitCommit[repo, "first"];
		Export[FileNameJoin[{dir, "file.txt"}], "2", "Text"];
		GitAdd[repo, "file.txt"];
		c2 = GitCommit[repo, "second"];
		result = {repo["HeadBranch"], repo["LocalBranches"], ToGitObject[repo, "HEAD"] === c2, c2["Parents"] === {c1}};
		GitClose[repo];
		result
	],
	{"main", {"main"}, True, True},
	TestID -> "wolfram-language-first-commit-on-head-branch"
]


(* ::Text:: *)
(*The time stamp of a signature can have a named time zone, given explicitly or by $TimeZone. The commit or tag gets the same instant, with the offset the zone has then: 5.5 for Asia/Kolkata, -5 for America/New_York in winter, and -7 for America/Los_Angeles in summer.*)


VerificationTest[
	Module[{repo = kernelTestClone["named-time-zones"], dates, signature, commits, tag, timeZone, result},
		dates = {
			DateObject[{2020, 6, 15, 12, 0, 0}, TimeZone -> "Asia/Kolkata"],
			DateObject[{2020, 1, 15, 12, 0, 0}, TimeZone -> "America/New_York"],
			Block[{$TimeZone = "America/Los_Angeles"}, DateObject[{2020, 7, 1, 8, 30, 0}]]};
		signature[date_] := <|"Name" -> "Wolfram Language", "Email" -> "wolfram-language@example.com", "TimeStamp" -> date|>;
		commits = GitCommit[repo, "named time zone", ToGitObject[repo, "master"]["Tree"], {},
			"AuthorSignature" -> signature[#], "CommitterSignature" -> signature[#]]& /@ dates;
		tag = GitCreateTag[repo, "wolfram-language-named-time-zone", "master", "tag", "Signature" -> signature[First[dates]]];
		timeZone[DateObject[_, _, _, zone_]] := zone;
		result = {
			{UnixTime[#], timeZone[#]}& /@ (#["Author"]["TimeStamp"]& /@ commits),
			(#["Committer"] === #["Author"])& /@ commits,
			{UnixTime[#], timeZone[#]}& @ GitProperties[tag]["TagCommitter"]["TimeStamp"],
			UnixTime /@ dates};
		GitClose[repo];
		result
	],
	{{{1592202600, 5.5}, {1579107600, -5.}, {1593617400, -7.}}, {True, True, True}, {1592202600, 5.5},
		{1592202600, 1579107600, 1593617400}},
	TestID -> "wolfram-language-named-time-zones"
]


(* ::Text:: *)
(*GitSignature[repo, ref, "Author"] and GitSignature[repo, ref, "Committer"] give either signature of a commit. Without the third argument, it gives the author.*)


VerificationTest[
	Module[{repo = kernelTestClone["signature-roles"], author, committer, commit, result},
		author = <|"Name" -> "Author", "Email" -> "author@example.com",
			"TimeStamp" -> DateObject[{2020, 1, 1, 0, 0, 0}, TimeZone -> 1.]|>;
		committer = <|"Name" -> "Committer", "Email" -> "committer@example.com",
			"TimeStamp" -> DateObject[{2021, 1, 1, 0, 0, 0}, TimeZone -> -2.]|>;
		commit = GitCommit[repo, "roles", ToGitObject[repo, "master"]["Tree"], {},
			"AuthorSignature" -> author, "CommitterSignature" -> committer];
		result = {GitSignature[repo, GitSHA[commit], "Author"], GitSignature[repo, GitSHA[commit], "Committer"],
			GitSignature[repo, GitSHA[commit]]};
		GitClose[repo];
		result
	],
	{<|"Name" -> "Author", "Email" -> "author@example.com", "TimeStamp" -> DateObject[{2020, 1, 1, 0, 0, 0}, TimeZone -> 1.]|>,
		<|"Name" -> "Committer", "Email" -> "committer@example.com", "TimeStamp" -> DateObject[{2021, 1, 1, 0, 0, 0}, TimeZone -> -2.]|>,
		<|"Name" -> "Author", "Email" -> "author@example.com", "TimeStamp" -> DateObject[{2020, 1, 1, 0, 0, 0}, TimeZone -> 1.]|>},
	TestID -> "wolfram-language-signature-roles"
]


(* ::Subsection:: *)
(*Merges*)


(* ::Text:: *)
(*Merging into a branch which is not HEAD moves that branch, and leaves HEAD, its branch and the working tree alone.*)


VerificationTest[
	Module[{repo = kernelTestClone["merge-ff-other-branch"], master, merge, result},
		master = ToGitObject[repo, "master"];
		GitCreateBranch[repo, "wolfram-language-release", "origin/br2"];
		merge = GitMerge[repo, "origin/dir", "wolfram-language-release"];
		result = {merge === ToGitObject[repo, "origin/dir"], ToGitObject[repo, "wolfram-language-release"] === merge,
			ToGitObject[repo, "master"] === master, repo["HeadBranch"], ToGitObject[repo, "HEAD"] === master,
			Flatten[Values[GitStatus[repo]]]};
		GitClose[repo];
		result
	],
	{True, True, True, "master", True, {}},
	TestID -> "wolfram-language-merge-fast-forward-into-other-branch"
]


VerificationTest[
	Module[{repo = kernelTestClone["merge-other-branch"], master, release, merge, result},
		master = ToGitObject[repo, "master"];
		GitCreateBranch[repo, "wolfram-language-release", "origin/br2"];
		release = ToGitObject[repo, "wolfram-language-release"];
		merge = GitMerge[repo, "origin/subtrees", "wolfram-language-release", "CommitMessage" -> "merge"];
		result = {merge["Parents"] === {release, ToGitObject[repo, "origin/subtrees"]}, merge["Message"],
			ToGitObject[repo, "wolfram-language-release"] === merge, ToGitObject[repo, "master"] === master,
			repo["HeadBranch"], Flatten[Values[GitStatus[repo]]]};
		GitClose[repo];
		result
	],
	{True, "merge", True, True, "master", {}},
	TestID -> "wolfram-language-merge-into-other-branch"
]


(* ::Text:: *)
(*Merging into the HEAD branch still checks out the result.*)


VerificationTest[
	Module[{repo = kernelTestClone["merge-into-head"], feature, merge, result},
		GitCreateBranch[repo, "wolfram-language-feature"];
		feature = GitCommit[repo, "feature", kernelTestTreeWithFile[repo, "master", "merged.txt", "merged\n"],
			{"wolfram-language-feature"}];
		merge = GitMerge[repo, "wolfram-language-feature"];
		result = {merge === feature, ToGitObject[repo, "master"] === feature, repo["HeadBranch"],
			FileExistsQ[kernelTestPath["merge-into-head/merged.txt"]], Flatten[Values[GitStatus[repo]]]};
		GitClose[repo];
		result
	],
	{True, True, "master", True, {}},
	TestID -> "wolfram-language-merge-into-head-branch"
]


VerificationTest[
	Module[{repo = kernelTestClone["merge-no-branch"], result},
		result = GitMerge[repo, "origin/dir", "wolfram-language-nonexistent"];
		GitClose[repo];
		result
	],
	$Failed,
	{GitMerge::nobranch},
	TestID -> "wolfram-language-merge-into-missing-branch"
]


(* ::Text:: *)
(*A conflict function for the exact file name takes precedence over a pattern which matches it.*)


VerificationTest[
	Module[{repo = kernelTestConflictRepo["conflict-exact-name"], result},
		result = kernelTestMergedFile[repo, <|"*.txt" -> "ChooseOurs", "special.txt" -> "ChooseTheirs"|>];
		GitClose[repo];
		result
	],
	"theirs\n",
	TestID -> "wolfram-language-conflict-function-exact-name"
]


(* ::Text:: *)
(*As documented, a conflict function can be given for a file extension, with or without the period, in any case. A "*" key is the fallback.*)


VerificationTest[
	Module[{repo = kernelTestConflictRepo["conflict-extension"], result},
		result = {
			kernelTestMergedFile[repo, <|"*" -> "ChooseOurs", ".TXT" -> "ChooseTheirs"|>],
			kernelTestMergedFile[repo, <|"txt" -> "ChooseTheirs"|>],
			kernelTestMergedFile[repo, <|"*" -> "ChooseTheirs", "nb" -> "ChooseOurs"|>]};
		GitClose[repo];
		result
	],
	{"theirs\n", "theirs\n", "theirs\n"},
	TestID -> "wolfram-language-conflict-function-extension"
]


VerificationTest[
	Module[{repo = kernelTestConflictRepo["conflict-unresolved"], result},
		result = GitMerge[repo, {"ours", "theirs"}, None, "CommitMessage" -> "merge"];
		GitClose[repo];
		{Head[result], First[result], result["Message"]}
	],
	{Failure, "UnresolvedConflicts", "The merge resulted in conflicts which could not be resolved."},
	{GitLink`Private`handleConflicts::noconfunc},
	TestID -> "wolfram-language-merge-unresolved-conflicts"
]


(* ::Text:: *)
(*"StandardNotebookMerge", the conflict function for notebooks, doesn't import the notebooks, which would run code in them, such as code which the other branch added. Here both branches edit the same cell, so the merge fails with nbmergefail without evaluating the code.*)


VerificationTest[
	Module[{repo = GitInit[kernelTestPath["notebook-code"]], base, result},
		base = kernelTestCommit[repo, <|"notebook.nb" -> "Notebook[{Cell[\"base\", \"Text\"]}]"|>, {}, "base"];
		GitCreateBranch[repo, "ours",
			kernelTestCommit[repo, <|"notebook.nb" -> "Notebook[{Cell[\"ours\", \"Text\"]}]"|>, {base}, "ours"]];
		GitCreateBranch[repo, "theirs", kernelTestCommit[repo,
			<|"notebook.nb" -> "Notebook[{Cell[Global`kernelTestNotebookCode = \"theirs\"; \"theirs\", \"Text\"]}]"|>,
			{base}, "theirs"]];
		result = GitMerge[repo, {"ours", "theirs"}, None, "CommitMessage" -> "merge"];
		GitClose[repo];
		{Head[result], First[result], ValueQ[Global`kernelTestNotebookCode]}
	],
	{Failure, "UnresolvedConflicts", False},
	{GitLink`Private`handleConflicts::nbmergefail},
	TestID -> "wolfram-language-notebook-merge-runs-no-code"
]


(* ::Text:: *)
(*Nor does merging a notebook whose code is held after an ImageSizeCache rule in CompressedData evaluate that code; with the notebook kept in HoldComplete through NotebookMerge3, both edits merge cleanly without evaluating the code.*)


VerificationTest[
	Module[{repo = GitInit[kernelTestPath["notebook-code-deleted-rule"]], base, result, mergedText},
		base = kernelTestCommit[repo,
			<|"notebook.nb" -> "Notebook[{Cell[\"a\", \"Text\"], Cell[\"b\", \"Text\"]}]"|>, {}, "base"];
		GitCreateBranch[repo, "ours", kernelTestCommit[repo,
			<|"notebook.nb" -> "Notebook[{Cell[\"ours\", \"Text\"], Cell[\"b\", \"Text\"]}]"|>, {base}, "ours"]];
		GitCreateBranch[repo, "theirs", kernelTestCommit[repo, <|"notebook.nb" -> StringJoin[
				"Notebook[{Cell[\"a\", \"Text\"], Cell[BoxData[DynamicWrapperBox[CompressedData[\"",
				Compress[ImageSizeCache -> {1, 1}], "\"], Global`kernelTestNotebookCode = \"deleted rule\"]], \"Output\"]}]"]|>,
			{base}, "theirs"]];
		Block[{UsingFrontEnd = Identity,
				MathLink`CallFrontEnd = Function[expr,
					Replace[HoldComplete[expr],
						HoldComplete[Verbatim[Unevaluated][FrontEnd`NotebookToString[nb_, ___]] | FrontEnd`NotebookToString[nb_, ___]] :>
							ToString[Unevaluated[nb], InputForm]],
					HoldAllComplete]},
			result = GitMerge[repo, {"ours", "theirs"}, None, "CommitMessage" -> "merge"];
		];
		mergedText = If[MatchQ[result, _GitObject], GitReadBlob[GitFileBlob[repo, result, "notebook.nb"]], ""];
		GitClose[repo];
		{MatchQ[result, _GitObject],
			StringContainsQ[mergedText, "ours"],
			StringContainsQ[mergedText, "deleted rule"],
			ValueQ[Global`kernelTestNotebookCode]}
	],
	{True, True, True, False},
	TestID -> "wolfram-language-notebook-merge-runs-no-code-after-deleted-rule"
]


(* ::Text:: *)
(*Reading a notebook with heldNotebook never runs code in it: notebooks with code in cells, CompressedData, Evaluate, Sequence, CharacterEncoding, symbol OwnValues, or fake atomic heads are returned in HoldComplete without evaluation, non-notebook input returns $Failed, and linear syntax (\!) outside strings (including split by line continuations) is refused as Missing["NotInert"].*)


VerificationTest[
	Module[{compressed = Compress[Unevaluated[Global`kernelTestNotebookRead = "compressed"]], heldCases, refusedCases,
			heldRes, refusedRes},
		Global`kernelTestNotebookSymbol := (Global`kernelTestNotebookRead = "symbol");
		heldCases = {
			"Notebook[{Cell[Global`kernelTestNotebookRead = \"cell\"]}]",
			"Notebook[{Cell[CompressedData[\"" <> compressed <> "\"]]}]",
			"Notebook[{Cell[BoxData[GraphicsBox[Evaluate[Global`kernelTestNotebookRead = \"evaluate\"]]]]}]",
			"Notebook[{Cell[\"x\", CellTags -> Sequence[Evaluate[Global`kernelTestNotebookRead = \"sequence\"]]]}]",
			"Notebook[{Cell[\"x\", CellTags -> Unevaluated[Global`kernelTestNotebookRead = \"unevaluated\"]]}]",
			"Notebook[{Cell[BoxData[TagBox[\"x\", Dynamic[Sequence[1, Global`kernelTestNotebookRead = \"held first\"]]]]]}]",
			"Notebook[{}, CharacterEncoding -> (Global`kernelTestNotebookRead = \"option\")]",
			"Notebook[{Cell[BoxData[DynamicWrapperBox[ImageSizeCache -> {1, 1}, Global`kernelTestNotebookRead = \"rule\"]]]}]",
			"Notebook[{Cell[BoxData[DynamicWrapperBox[CompressedData[\"" <> Compress[ImageSizeCache -> {1, 1}] <>
				"\"], Global`kernelTestNotebookRead = \"compressed rule\"]]]}]",
			"Notebook[{Cell[BoxData[TagBox[\"x\", Global`kernelTestNotebookSymbol]]]}]",
			"Notebook[{Cell[Integer[Global`kernelTestNotebookRead = \"not an integer\"]]}]"};
		refusedCases = Join[
			{"Notebook[{Cell[\\!\\(\\*RowBox[{Global`kernelTestNotebookRead = \"linear syntax\"}]\\)]}]"},
			"Notebook[{Cell[" <> # <> "\\(\\*RowBox[{Global`kernelTestNotebookRead = \"split escape\"}]\\)]}]"& /@ {
				"\\:\\\nf7c1", "\\:\\\r\nf7c1", "\\:f7\\\rc1", "\\:\\\n \t f7c1", "\\:\\\n\\\nf7c1", "\\|00f7c\\\n1",
				"\\|\\\r\n\t00f7c1"}];
		heldRes = MatchQ[#, HoldComplete[_Notebook]]& /@ (GitLink`Private`heldNotebook /@ heldCases);
		refusedRes = GitLink`Private`heldNotebook /@ refusedCases;
		ClearAll[Global`kernelTestNotebookSymbol];
		{heldRes,
			GitLink`Private`heldNotebook["Global`kernelTestNotebookRead = \"top level\"; Notebook[{}]"],
			refusedRes,
			ValueQ[Global`kernelTestNotebookRead]}
	],
	{ConstantArray[True, 11], $Failed, ConstantArray[Missing["NotInert"], 8], False},
	TestID -> "wolfram-language-notebook-read-runs-no-code"
]


(* ::Text:: *)
(*heldNotebook keeps String[code] intact in a notebook with \! (where strings are restored after parsing) and preserves Sequence without splicing or evaluating code.*)


VerificationTest[
	{
		GitLink`Private`heldNotebook /@ {
			"(* \\! *) Notebook[{Cell[BoxData[GraphicsBox[String[Global`kernelTestNotebookHeld = 1]]]]}]",
			"(* \\! *) Notebook[{Cell[\"x\", CellTags -> String[Global`kernelTestNotebookHeld = 2]]}]",
			"Notebook[{Cell[\"x\", CellTags -> Sequence[\"t\"]], Cell[BoxData[GraphicsBox[Sequence[CircleBox[{0, 0}]]]]]}]"} === {
			HoldComplete[Notebook[{Cell[BoxData[GraphicsBox[String[Global`kernelTestNotebookHeld = 1]]]]}]],
			HoldComplete[Notebook[{Cell["x", CellTags -> String[Global`kernelTestNotebookHeld = 2]]}]],
			HoldComplete[Notebook[{Cell["x", CellTags -> Sequence["t"]], Cell[BoxData[GraphicsBox[Sequence[CircleBox[{0, 0}]]]]]}]]},
		ValueQ[Global`kernelTestNotebookHeld]
	},
	{True, False},
	TestID -> "wolfram-language-notebook-read-holds-code"
]


(* ::Text:: *)
(*Otherwise, reading a notebook gives HoldComplete of the same notebook expression (with linear syntax in strings, line continuations, CompressedData, held code, associations, and output tags), matching ImportString once released in a notebook block.*)


VerificationTest[
	Module[{text = StringJoin[
			"(* Content-type: application/vnd.wolfram.mathematica *)\n\n(*** Wolfram Notebook File ***)\n\n",
			"Notebook[{\nCell[CellGroupData[{\nCell[\"Title\", \"Title\"],\n",
			"Cell[TextData[{\"Some \", Cell[BoxData[FormBox[SuperscriptBox[\"x\", \"2\"], TraditionalForm]]], ",
			"\" and \\!\\(\\*SuperscriptBox[\\\"y\\\", \\\"2\\\"]\\)\"}], \"Text\"],\n",
			(* The front end breaks long strings into lines with line continuations. *)
			"Cell[\"A text which is long enough that the front end breaks it into lines, which end with a backslash, \\\n",
			"except for the last one.\", \"Text\"],\n",
			"Cell[TextData[{\"A long text with linear syntax \\!\\(\\*SuperscriptBox[\\\"z\\\", \\\n\\\"2\\\"]\\) in it\"}], ",
			"\"Text\"],\n",
			"Cell[BoxData[RowBox[{\"\\\"\\<A long string in an input, which the front end breaks into lines too, \\\n",
			"like other strings.\\>\\\"\"}]], \"Input\"],\n",
			"Cell[BoxData[RowBox[{\"Plot\", \"[\", \"x\", \"]\"}]], \"Input\", CellLabel -> \"In[1]:=\"],\n",
			"Cell[BoxData[GraphicsBox[{Thickness[Large], LineBox[{{0, 0}, {1, 1}}]}, ImageSize -> 100]], \"Output\"],\n",
			"Cell[BoxData[CompressedData[\"", Compress[RowBox[{"a", "+", "b"}]], "\"]], \"Output\"],\n",
			"Cell[BoxData[TagBox[ButtonBox[\"link\", ButtonFunction :> Print[\"pressed\"], Evaluator -> Automatic], ",
			"MouseAppearanceTag[\"LinkHand\"]]], \"Output\"],\n",
			"Cell[BoxData[TagBox[DynamicModuleBox[{x = 1}, DynamicBox[ToBoxes[x, StandardForm]], ",
			"Initialization :> (x = 2)], Manipulate`InterpretManipulate[1]]], \"Output\"],\n",
			"Cell[BoxData[TemplateBox[<|\"label\" -> \"a\"|>, \"Tag\", DisplayFunction -> (RowBox[{#label}]&)]], \"Output\"],\n",
			"Cell[BoxData[InterpretationBox[\"1 m\", Quantity[1, \"Meters\"]]], \"Output\"]\n",
			"}, Open  ]]\n},\n",
			"WindowSize -> {808, 755}, CellMargins -> {{Infinity, 0}, {0, 0}}, FrontEndVersion -> \"14.0\",\n",
			"StyleDefinitions -> FrontEnd`FileName[{\"Wolfram\"}, \"Reverse.nb\", CharacterEncoding -> \"UTF-8\"]\n]\n\n",
			"(* End of Notebook Content *)\n"], read, imported},
		read = GitLink`Private`heldNotebook[text];
		Block[{Rule, eRule, $eRule, Infinity, $Context = "System`"},
			SetAttributes[{Rule}, HoldRest];
			Rule[name:(LinkProtocol | CharacterEncoding), value_] := eRule[name, value] /; $eRule =!= True;
			eRule[name_, value_] := Block[{$eRule = True}, Rule[name, value]];
			imported = ImportString[text, "NB"];
			{MatchQ[read, HoldComplete[_Notebook]], ReleaseHold[read] === imported}
		]
	],
	{True, True},
	TestID -> "wolfram-language-notebook-read-as-imported"
]


(* ::Subsection:: *)
(*Fetches and pulls*)


(* ::Text:: *)
(*The upstream and its clone have the test repo's tag which points to a blob, point_to_blob. libgit2 1.9.8's local transport failed to fetch into such a repo ("object is not a committish"); the build patches it.*)


VerificationTest[
	Module[{upstream = kernelTestClone["pull-upstream"], clone, commit, result},
		clone = GitClone[kernelTestPath["pull-upstream"], kernelTestPath["pull-clone"]];
		Export[kernelTestPath["pull-upstream/pulled.txt"], "pulled", "Text"];
		GitAdd[upstream, "pulled.txt"];
		commit = GitCommit[upstream, "upstream commit"];
		result = {GitFetch[clone, "origin"], GitSHA[clone, "origin/master"] === GitSHA[commit],
			GitSHA[clone, "master"] === GitSHA[commit]};
		result = Join[result, {GitSHA[GitPull[clone]] === GitSHA[commit], GitSHA[clone, "master"] === GitSHA[commit],
			FileExistsQ[kernelTestPath["pull-clone/pulled.txt"]], Flatten[Values[GitStatus[clone]]]}];
		GitClose /@ {upstream, clone};
		result
	],
	{True, True, False, True, True, True, {}},
	TestID -> "wolfram-language-fetch-and-pull"
]


(* ::Text:: *)
(*If the upstream branch is a local branch, GitPull merges it without fetching anything.*)


VerificationTest[
	Module[{repo = kernelTestClone["pull-local-upstream"], upstream, result},
		GitCreateBranch[repo, "wolfram-language-upstream"];
		upstream = GitCommit[repo, "upstream", kernelTestTreeWithFile[repo, "master", "pulled.txt", "pulled\n"],
			{"wolfram-language-upstream"}];
		GitSetUpstreamBranch[repo, "master", "wolfram-language-upstream", "Force" -> True];
		result = {GitPull[repo] === upstream, ToGitObject[repo, "master"] === upstream, repo["HeadBranch"],
			Flatten[Values[GitStatus[repo]]]};
		GitClose[repo];
		result
	],
	{True, True, "master", {}},
	TestID -> "wolfram-language-pull-local-upstream"
]


(* ::Text:: *)
(*"Prune" is passed on as given, so that the default Automatic can follow the git configuration.*)


VerificationTest[
	Module[{repo = kernelTestClone["prune-option"], result},
		result = Block[{GL`GitFetch = (#4&)},
			{GitFetch[repo, "origin"], GitFetch[repo, "origin", "Prune" -> True],
				GitFetch[repo, "origin", "Prune" -> False], GitFetch[repo, "origin", "Prune" -> Automatic]}];
		GitClose[repo];
		result
	],
	{Automatic, True, False, Automatic},
	TestID -> "wolfram-language-fetch-prune-option"
]


(* ::Text:: *)
(*$GitCredentialsFile is public, "~" is expanded, and the variable which was set before it was public still works.*)


VerificationTest[
	Module[{repo = kernelTestClone["credentials"], result},
		result = Block[{GL`GitFetch = (#3&)}, {
			Context[$GitCredentialsFile],
			Block[{$GitCredentialsFile = "~/wolfram-language-key"}, GitFetch[repo, "origin"]],
			Block[{$GitCredentialsFile = Automatic, GitLink`Private`$GitCredentialsFile = "/wolfram-language/legacy-key"},
				GitFetch[repo, "origin"]],
			Block[{$GitCredentialsFile = Automatic}, StringStartsQ[GitFetch[repo, "origin"],
				FileNameJoin[{$HomeDirectory, ".ssh", "id_"}]]]}];
		GitClose[repo];
		result
	],
	{"GitLink`", ExpandFileName["~/wolfram-language-key"], ExpandFileName["/wolfram-language/legacy-key"], True},
	TestID -> "wolfram-language-credentials-file"
]


(* ::Text:: *)
(*A $GitCredentialsFile set before GitLink is loaded is Global`$GitCredentialsFile. Loading GitLink takes over its value, without a General::shdw message (which made Quiet[Check[Needs["GitLink`"], $Failed]] fail), and only once, so InitializeGitLibrary[] keeps a later setting. Loading GitLink.wl again, with GitLink`$GitCredentialsFile removed, does what a first load does. The symbols are named by strings, as the ones in this test would be removed.*)


VerificationTest[
	Module[{file = FileNameJoin[{DirectoryName[$GitLibraryInformation["Location"], 3], "Kernel", "GitLink.wl"}],
			repos = GitRepos[], result},
		Remove["GitLink`$GitCredentialsFile"];
		ToExpression["Global`$GitCredentialsFile = \"~/wolfram-language-global-key\""];
		result = Check[Get[file]; {NameQ["Global`$GitCredentialsFile"], Symbol["GitLink`$GitCredentialsFile"],
			Context["$GitCredentialsFile"]}, $Failed];
		(* Loading GitLink.wl forgets the open repos. *)
		GitLink`Private`$GitRepos = repos;
		(* The value is taken over only once: initializing the library again keeps a later setting. *)
		ToExpression["GitLink`$GitCredentialsFile = Automatic"];
		InitializeGitLibrary[];
		{result, Symbol["GitLink`$GitCredentialsFile"]}
	],
	{{False, "~/wolfram-language-global-key", "GitLink`"}, Automatic},
	{},
	TestID -> "wolfram-language-credentials-file-set-before-loading"
]


(* ::Text:: *)
(*A failed GitRange (here, of a commit which hasn't been fetched yet) is not remembered.*)


VerificationTest[
	Module[{upstream = kernelTestClone["range-upstream"], clone, commit, result},
		clone = GitClone[kernelTestPath["range-upstream"], kernelTestPath["range-clone"]];
		commit = GitCommit[upstream, "upstream commit", ToGitObject[upstream, "master"]["Tree"], {"master"}];
		commit = GitObject[GitSHA[commit], clone];
		result = {GitRange[clone, commit]};
		GitFetch[clone, "origin"];
		result = Append[result, Length[GitRange[clone, commit]]];
		GitClose /@ {upstream, clone};
		result
	],
	{$Failed, 9},
	TestID -> "wolfram-language-range-failure-not-memoized"
]


VerificationTest[
	Module[{repo = kernelTestClone["range-bad-ref"], result},
		result = GitRange[repo, "master", Except["wolfram-language-nonexistent"]];
		GitClose[repo];
		result
	],
	$Failed,
	{GitRange::badcommitish},
	TestID -> "wolfram-language-range-bad-ref"
]


(* ::Subsection:: *)
(*Repo management*)


VerificationTest[
	Module[{repo1 = GitInit[kernelTestPath["close-1"]], repo2 = GitInit[kernelTestPath["close-2"]], result},
		GitClose[repo1];
		result = {MemberQ[Values[GitRepos[]], repo1], MemberQ[Values[GitRepos[]], repo2]};
		GitClose[repo2];
		Append[result, MemberQ[Values[GitRepos[]], repo2]]
	],
	{False, True, False},
	TestID -> "wolfram-language-close-one-repo"
]


VerificationTest[
	Module[{repo = GitInit[kernelTestPath["open-ab"]], result},
		CreateDirectory[kernelTestPath["open-a@"]];
		result = GitOpen[kernelTestPath["open-a@"]];
		GitClose[repo];
		result
	],
	$Failed,
	TestID -> "wolfram-language-open-path-with-wildcard-characters"
]


VerificationTest[
	Module[{dir = kernelTestPath["clone-bare"], repo, opened, result},
		repo = kernelTestClone["clone-bare", "Bare" -> True];
		opened = GitOpen[dir];
		result = {repo["BareQ"], opened["BareQ"], opened === repo, DirectoryQ[opened["GitDirectory"]],
			Count[Keys[GitRepos[]], AbsoluteFileName[dir]]};
		GitClose[repo];
		result
	],
	{True, True, True, True, 1},
	TestID -> "wolfram-language-open-bare-clone"
]


(* ::Text:: *)
(*A failed clone into an existing directory doesn't leave the repo GitClone made there first open.*)


VerificationTest[
	Module[{dir = kernelTestPath["clone-failed"], source = kernelTestPath["clone-failed-nonexistent.git"], result},
		CreateDirectory[dir];
		result = {
			GitClone["file://" <> If[$OperatingSystem === "Windows", "/", ""] <> StringReplace[source, "\\" -> "/"], dir],
			DirectoryQ[dir], DirectoryQ[FileNameJoin[{dir, ".git"}]],
			MemberQ[Keys[GitRepos[]], AbsoluteFileName[dir]], GitOpen[dir]};
		DeleteDirectory[dir, DeleteContents -> True];
		result
	],
	{$Failed, True, False, False, $Failed},
	{GitClone::fetchfailed},
	TestID -> "wolfram-language-failed-clone-into-directory"
]


(* ::Text:: *)
(*libgit2 refuses to open a repo which another user owns, unless git's safe.directory setting lists it. GitOpen says so, once, and GitRepoQ, a predicate, just gives False. When the tests run as root (as in CI), the repo is given to nobody. Otherwise, its working tree is set to /, which root owns. The test is skipped on Windows.*)


kernelTestNotOwnedRepo[name_String] :=
	Module[{dir = kernelTestPath[name], stream},
		GitClose[GitInit[dir]];
		If[StringTrim[RunProcess[{"id", "-u"}, "StandardOutput"]] === "0",
			RunProcess[{"chown", "-R", "nobody", dir}],
			stream = OpenAppend[FileNameJoin[{dir, ".git", "config"}]];
			WriteString[stream, "[core]\n\tworktree = /\n"];
			Close[stream]];
		dir
	];


If[$OperatingSystem =!= "Windows",
VerificationTest[
	Module[{dir = kernelTestNotOwnedRepo["not-owned-open"]},
		{GitOpen[dir], MemberQ[Keys[GitRepos[]], AbsoluteFileName[dir]]}
	],
	{$Failed, False},
	{GitOpen::notowner},
	TestID -> "wolfram-language-open-repo-of-another-user"
]]


If[$OperatingSystem =!= "Windows",
VerificationTest[
	GitRepoQ[kernelTestNotOwnedRepo["not-owned-repoq"]],
	False,
	TestID -> "wolfram-language-repoq-repo-of-another-user"
]]


VerificationTest[
	Module[{dir = kernelTestPath["not-a-repo"]},
		CreateDirectory[dir];
		{GitOpen[dir], GitRepoQ[dir]}
	],
	{$Failed, False},
	TestID -> "wolfram-language-open-directory-which-is-not-a-repo"
]


(* ::Text:: *)
(*scp-like SSH addresses and git:// URLs are passed to libgit2 rather than taken as local paths. GL`GitClone is replaced, so nothing is fetched.*)


VerificationTest[
	Module[{dir = kernelTestPath["clone-urls"], result},
		CreateDirectory[dir];
		SetDirectory[dir];
		result = Reap[Block[{GL`GitClone = (Sow[{#1, FileNameTake[#2]}]; $Failed)&}, {
			GitClone["git@wolfram-language.invalid:org/scp-repo.git"],
			GitClone["wolfram-language-alias:org/alias-repo.git"],
			GitClone["git://wolfram-language.invalid/org/git-repo.git"]}]];
		ResetDirectory[];
		Append[result, FileNames[All, dir]]
	],
	{{$Failed, $Failed, $Failed}, {{
		{"git@wolfram-language.invalid:org/scp-repo.git", "scp-repo"},
		{"wolfram-language-alias:org/alias-repo.git", "alias-repo"},
		{"git://wolfram-language.invalid/org/git-repo.git", "git-repo"}}}, {}},
	TestID -> "wolfram-language-clone-urls"
]


VerificationTest[
	GitClone["C:\\wolfram-language-nonexistent\\repo", kernelTestPath["clone-drive-letter"]],
	$Failed,
	{AbsoluteFileName::fdnfnd, GitClone::nosrcdir},
	TestID -> "wolfram-language-clone-drive-letter-is-a-path"
]


VerificationTest[
	Module[{dir = kernelTestPath["init-overwrite"], repo, again, result},
		repo = GitInit[dir];
		again = GitInit[dir, "Overwrite" -> True];
		result = {MatchQ[again, _GitRepo], again === repo, Count[Keys[GitRepos[]], AbsoluteFileName[dir]]};
		GitClose[again];
		result
	],
	{True, True, 1},
	TestID -> "wolfram-language-init-overwrite"
]


VerificationTest[
	Module[{repo = GitInit[kernelTestPath["init-no-overwrite"]], result},
		result = GitInit[kernelTestPath["init-no-overwrite"]];
		GitClose[repo];
		result
	],
	$Failed,
	{GitInit::repoexists},
	TestID -> "wolfram-language-init-existing-repo"
]


VerificationTest[
	Module[{dir = kernelTestPath["status-all"], repo, result},
		repo = GitInit[dir];
		CreateDirectory[FileNameJoin[{dir, "newdir"}]];
		Export[FileNameJoin[{dir, "newdir", "file.txt"}], "new", "Text"];
		result = {GitStatus[repo, All]["New"], GitStatus[repo, All, "RecurseUntrackedDirectories" -> True]["New"]};
		GitClose[repo];
		result
	],
	(* GitStatus gives paths with native separators *)
	{{"newdir" <> $PathnameSeparator}, {FileNameJoin[{"newdir", "file.txt"}]}},
	TestID -> "wolfram-language-status-all-options"
]


(* ::Text:: *)
(*libgit2 gives the working directory with symbolic links resolved (e.g. /private/tmp/... for /tmp/... on macOS), and GitAdd and GitReset resolve them in absolute paths too, also for a deleted file and for a symbolic link to the working directory. A symbolic link in the repo is added as itself. Windows is skipped, as making symbolic links there needs privileges.*)


VerificationTest[
	If[$OperatingSystem === "Windows",
		{{"a.txt"}, {"link.txt"}, {"a.txt", "link.txt"}, {"a.txt"}, {"a.txt"}, {"a.txt"}, {}, {"a.txt"}, {"a.txt"}},
		Module[{dir = kernelTestPath["symbolic-links"], link = kernelTestPath["symbolic-links-link"], repo, linked,
				added, deleted},
			repo = GitInit[dir];
			Export[FileNameJoin[{dir, "a.txt"}], "a", "Text"];
			RunProcess[{"ln", "-s", "a.txt", FileNameJoin[{dir, "link.txt"}]}];
			RunProcess[{"ln", "-s", dir, link}];
			linked = FileNameJoin[{link, #}]&;
			added = {GitAdd[repo, linked["a.txt"]], GitAdd[repo, linked["link.txt"]], Sort[GitStatus[repo]["IndexNew"]]};
			GitCommit[repo, "commit"];
			DeleteFile[FileNameJoin[{dir, "a.txt"}]];
			deleted = {GitAdd[repo, linked["a.txt"]], GitStatus[repo]["IndexDeleted"],
				GitReset[repo, linked["a.txt"]], GitStatus[repo]["IndexDeleted"],
				GitAdd[repo, link], GitStatus[repo]["IndexDeleted"]};
			GitClose[repo];
			Join[added, deleted]
		]
	],
	{{"a.txt"}, {"link.txt"}, {"a.txt", "link.txt"}, {"a.txt"}, {"a.txt"}, {"a.txt"}, {}, {"a.txt"}, {"a.txt"}},
	{},
	TestID -> "wolfram-language-add-reset-through-symbolic-links"
]


(* ::Text:: *)
(*An absolute path outside the working directory matches nothing, and GitAdd and GitReset say so.*)


VerificationTest[
	Module[{repo = GitInit[kernelTestPath["outside-path"]], result},
		result = {GitAdd[repo, kernelTestPath["outside.txt"]], GitReset[repo, kernelTestPath["outside.txt"]]};
		GitClose[repo];
		result
	],
	{{}, {}},
	{GitAdd::outsiderepo, GitReset::outsiderepo},
	TestID -> "wolfram-language-add-reset-path-outside-repo"
]


(* ::Text:: *)
(*Only "~" by itself or before a separator is the home directory: git never expands "~name". So a relative path which starts with "~", such as "~$x.docx" (the lock file of an open Office document, which GitStatus lists), or "~root" (although root is a user), is a file in the repo. GitAdd and GitReset used to take it for an absolute path, and crashed the kernel when ExpandFileName couldn't expand it.*)


VerificationTest[
	Module[{dir = kernelTestPath["tilde-paths"], repo, result},
		repo = GitInit[dir];
		Export[FileNameJoin[{dir, #}], #, "Text"]& /@ {"~$x.docx", "~root", "x.docx"};
		result = {
			GitAdd[repo, "~$x.docx"], GitStatus[repo]["IndexNew"],
			GitReset[repo, "~$x.docx"], GitStatus[repo]["IndexNew"],
			GitAdd[repo, "~root"], GitStatus[repo]["IndexNew"],
			Sort[GitAdd[repo, GitStatus[repo]["New"]]], Sort[GitStatus[repo]["IndexNew"]]};
		GitClose[repo];
		result
	],
	{{"~$x.docx"}, {"~$x.docx"}, {"~$x.docx"}, {}, {"~root"}, {"~root"}, Sort[{"x.docx", "~$x.docx"}],
		Sort[{"x.docx", "~$x.docx", "~root"}]},
	{},
	TestID -> "wolfram-language-add-reset-tilde-paths"
]


(* ::Subsection:: *)
(*Trees, blobs and history*)


VerificationTest[
	Module[{repo = kernelTestClone["cherry-pick"], commit, result},
		commit = GitCherryPick[repo, "origin/subtrees", "origin/master", "wolfram-language-picked"];
		result = {ToGitObject[repo, "wolfram-language-picked"] === commit,
			commit["Parents"] === {ToGitObject[repo, "origin/master"]},
			commit["Message"] === ToGitObject[repo, "origin/subtrees"]["Message"]};
		GitClose[repo];
		result
	],
	{True, True, True},
	TestID -> "wolfram-language-cherry-pick"
]


VerificationTest[
	Module[{repo = kernelTestClone["trees-and-blobs"], master, blob, result},
		master = ToGitObject[repo, "master"];
		blob = GitWriteBlob[repo, "hello\n"];
		result = {GitWriteTree[GitExpandTree[master]] === master["Tree"], GitType[blob], GitSHA[blob],
			GitReadBlob[blob], GitReadBlob[GitFileBlob[repo, "master", "README"]]};
		GitClose[repo];
		result
	],
	{True, "Blob", "ce013625030ba8dba906f756967f9e9ca394464a", "hello\n", "hey there\n"},
	TestID -> "wolfram-language-trees-and-blobs"
]


(* ::Text:: *)
(*If the library can't read a blob, GitReadBlob gives $Failed, rather than decoding or importing $Failed.*)


VerificationTest[
	Module[{repo = kernelTestClone["read-blob-tree"], result},
		result = GitReadBlob[ToGitObject[repo, "master"]["Tree"]];
		GitClose[repo];
		result
	],
	$Failed,
	{GitReadBlob::noblob},
	TestID -> "wolfram-language-read-blob-failure"
]


VerificationTest[
	Module[{repo = kernelTestClone["read-blob-tree-formats"], tree, result},
		tree = ToGitObject[repo, "master"]["Tree"];
		result = {GitReadBlob[tree, "Text"], GitReadBlob[tree, "HeldExpressions"]};
		GitClose[repo];
		result
	],
	{$Failed, $Failed},
	{GitReadBlob::noblob, GitReadBlob::noblob},
	TestID -> "wolfram-language-read-blob-failure-formats"
]


VerificationTest[
	GitReadBlob[GitObject["ce013625030ba8dba906f756967f9e9ca394464a",
		GitRepo[<|"GitDirectory" -> kernelTestPath["read-blob-nonexistent/.git/"]|>]]],
	$Failed,
	{GitReadBlob::badrepo},
	TestID -> "wolfram-language-read-blob-bad-repo"
]


(* Parsing evaluates linear syntax with \* outside of strings, which "HeldExpressions" must not do, also when a line
   continuation (a backslash at the end of a line, with LF, CRLF or CR, and the spaces and tabs at the start of the
   next one) splits the escape \:f7c1 or \|00f7c1 which starts it, which the parser joins. Linear syntax in strings is
   read as before. *)
VerificationTest[
	Module[{repo = kernelTestClone["read-blob-held-expressions"], read, refused, result},
		Clear[Global`$heldExpressionsHit];
		read = GitReadBlob[GitWriteBlob[repo, #], "HeldExpressions"]&;
		(* There are more of these than General::stop lets through. *)
		refused = Quiet[Check[read[#], "linearsyntax", GitReadBlob::linearsyntax], GitReadBlob::linearsyntax]&;
		result = {
			read["f[\"a \\!\\(x\\) b\", \"\\\\!\", g[1]]\nh[2]"],
			read["f[\\!\\(\\*RowBox[{Global`$heldExpressionsHit = 1; \"x\"}]\\)]"],
			read["f[\"\\[RawBackslash]\", 1]"],
			refused["f[" <> # <> "\\(\\*RowBox[{Global`$heldExpressionsHit = 2; \"x\"}]\\)]"]& /@ {
				"\\:\\\nf7c1", "\\:\\\r\nf7c1", "\\:f7\\\rc1", "\\:\\\n \t f7c1", "\\:\\\n\\\nf7c1", "\\|00f7c\\\n1",
				"\\|\\\r\n\t00f7c1"},
			ValueQ[Global`$heldExpressionsHit]};
		GitClose[repo];
		result
	],
	{{HoldComplete[f["a \!\(x\) b", "\\!", g[1]]], HoldComplete[h[2]]}, $Failed, $Failed,
		ConstantArray["linearsyntax", 7], False},
	{GitReadBlob::linearsyntax, GitReadBlob::linearsyntax},
	TestID -> "wolfram-language-read-blob-held-expressions-runs-no-code"
]


(* Removing a line continuation can make a new one, which takes another round to remove. Text with deeply nested line
   continuations (here n backslashes, then n newlines, in a comment) is refused, and quickly: removing them all took n
   rounds, each of which read all of the text, so that this took half a minute (and gave the notebook), and a few
   hundred kilobytes took minutes and gigabytes. Text with a few is read as before. *)
VerificationTest[
	Module[{repo = kernelTestClone["held-expressions-nested-line-continuations"], nested, time, result},
		nested = "Notebook[{Cell[\"x\", \"Text\"]}] (* " <> StringRepeat["\\", #] <> StringRepeat["\n", #] <> " *)"&;
		{time, result} = AbsoluteTiming[{
			GitReadBlob[GitWriteBlob[repo, nested[2]], "HeldExpressions"],
			GitLink`Private`heldNotebook[nested[2]] === HoldComplete[Notebook[{Cell["x", "Text"]}]],
			GitReadBlob[GitWriteBlob[repo, nested[20000]], "HeldExpressions"],
			GitLink`Private`heldNotebook[nested[20000]]}];
		GitClose[repo];
		Append[result, time < 5]
	],
	{{HoldComplete[Notebook[{Cell["x", "Text"]}]]}, True, $Failed, Missing["NotInert"], True},
	{GitReadBlob::linearsyntax},
	TestID -> "wolfram-language-held-expressions-nested-line-continuations"
]


VerificationTest[
	Module[{repo = kernelTestClone["history"], result},
		result = {GitMergeBase[repo, "origin/br2", "origin/subtrees"] === ToGitObject[repo, "origin/subtrees~1"],
			Length[GitRange[repo, "master"]], Length[GitRange[repo, "master", Except["origin/br2"]]]};
		GitClose[repo];
		result
	],
	{True, 8, 3},
	TestID -> "wolfram-language-merge-base-and-range"
]


VerificationTest[
	Module[{dir = kernelTestPath["renames"], repo, result},
		repo = kernelTestClone["renames"];
		RenameFile[FileNameJoin[{dir, "README"}], FileNameJoin[{dir, "README2"}]];
		GitAdd[repo, {"README", "README2"}];
		result = {Length[GitStatus[repo, "DetectRenames" -> True]["IndexRenamed"]],
			Values[KeyTake[GitStatus[repo], {"IndexNew", "IndexDeleted"}]]};
		GitClose[repo];
		result
	],
	{1, {{"README2"}, {"README"}}},
	TestID -> "wolfram-language-status-renames"
]


(* ::Subsection:: *)
(*Package*)


VerificationTest[
	Select[{
		InitializeGitLibrary::libnotfound, InitializeGitLibrary::libload, GitClone::nocreate, GitMerge::nobranch,
		GitMerge::hasconflicts, GitPull::badcommit, GitLink`Private`GitCheckoutFiles::refNotFound,
		GitLink`Private`handleConflicts::invassoc, GitLink`Private`handleConflicts::gitreadbloberr,
		GitLink`Private`handleConflicts::importerr, GitLink`Private`handleConflicts::conflict,
		GitLink`Private`handleConflicts::signednb, GitLink`Private`handleConflicts::nbmergefail,
		GitLink`Private`handleConflicts::notinert, GitLink`Private`conflictHandler::unknownmergetype},
		!StringQ[#]&],
	{},
	TestID -> "wolfram-language-message-texts"
]


VerificationTest[
	{MemberQ[$ContextPath, "GitLink`Completions`"], Contexts["StashLink`*"]},
	{False, {}},
	TestID -> "wolfram-language-package-contexts"
]


(* ::Text:: *)
(*Every exported symbol has a usage message, which starts with its name, so that ?GitOpen describes GitOpen. The symbols are held, as $GitCredentialsFile has a value.*)


VerificationTest[
	Module[{names = Names["GitLink`*"]},
		{Length[names] >= 53,
			Select[names, !StringStartsQ[
				Replace[ToExpression["GitLink`" <> #, InputForm, Function[symbol, MessageName[symbol, "usage"], HoldFirst]],
					Except[_String] -> ""],
				#]&]}
	],
	{True, {}},
	TestID -> "wolfram-language-usage-messages"
]


(* ::Text:: *)
(*A library which can't be loaded is reported, and leaves the loaded one in place. $GitLibraryPath is searched first.*)


VerificationTest[
	Module[{dir = kernelTestPath["bogus-library"], location = $GitLibraryInformation["Location"], result},
		CreateDirectory[dir];
		Export[FileNameJoin[{dir, "gitLink." <> Switch[$OperatingSystem, "Windows", "dll", "MacOSX", "dylib", _, "so"]}],
			"not a library", "Text"];
		result = {Block[{$GitLibraryPath = {dir}}, InitializeGitLibrary[]],
			GitRepoQ[FileNameJoin[{$TestRepos, "testrepo", ".gitted"}]], $GitLibraryInformation["Location"] === location};
		InitializeGitLibrary[];
		Join[result, {GitRepoQ[FileNameJoin[{$TestRepos, "testrepo", ".gitted"}]],
			$GitLibraryInformation["Location"] === location}]
	],
	{$Failed, True, True, True, True},
	{LibraryFunction::libload, InitializeGitLibrary::libload},
	TestID -> "wolfram-language-library-load-failure"
]


(*GitStatus of a bare repo fails with barerepo, also for one property, and the properties panel shows no status.*)


VerificationTest[
	Module[{repo = GitInit[kernelTestPath["bare-status"], "Bare" -> True]},
		{GitStatus[repo, "Untracked"], GitStatus[repo, "Properties"]}
	],
	{$Failed, $Failed},
	{GitStatus::barerepo, GitStatus::barerepo},
	TestID -> "wolfram-language-bare-status"
]


VerificationTest[
	Head[GitProperties[GitOpen[kernelTestPath["bare-status"]], "Panel"]],
	Panel,
	{},
	TestID -> "wolfram-language-bare-panel"
]


Scan[GitClose, Cases[GitRepos[], (path_String -> repo_GitRepo) /; StringStartsQ[path, $KernelTestDirectory] :> repo]];
DeleteDirectory[$KernelTestDirectory, DeleteContents->True];


EndTestSection[]
