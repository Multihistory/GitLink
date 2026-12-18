#!/usr/bin/env wolframscript
(* ::Package:: *)

(* Builds GitLink's documentation: turns the reference pages and guides in GitLink/Documentation, which are
   authoring notebooks, into the pages that the Documentation Center shows, with a search index.

   Usage:
     wolframscript -file scripts/build-docs.wls [output]

   (or WolframKernel -script scripts/build-docs.wls [output]). Writes the built documentation to output/Documentation
   (by default build/documentation/Documentation), which scripts/pack-paclet.sh --documentation packs into the paclet.
   Needs a front end, but not the GitLink library. CI runs it with Wolfram Engine 15.0, the version it's tested with.
   Exits with 1 if a page fails to build, or if a built page has a placeholder ("XXXX") or a link to a page that
   doesn't exist. *)

$repoRoot = ParentDirectory[DirectoryName[$InputFileName]];
$arguments = Which[
  MatchQ[$ScriptCommandLine, {first_String, ___} /; FileNameTake[first] === FileNameTake[$InputFileName]],
    Rest[$ScriptCommandLine],
  $ScriptCommandLine =!= {},
    $ScriptCommandLine,
  True,
    Replace[$CommandLine, {{___, "-script", _, rest___} :> {rest}, _ -> {}}]
];
$output = ExpandFileName @ Replace[$arguments, {{dir_String, ___} :> dir, _ -> FileNameJoin[{$repoRoot, "build", "documentation"}]}];

fail[message__] := (Print["ERROR: ", message]; Exit[1]);
warn[message__] := Print["WARNING: ", message];

(* Build from a copy that has only what the build reads, so that it doesn't see the library or the kernel code. *)
$source = FileNameJoin[{CreateDirectory[], "GitLink"}];
CreateDirectory[$source];
CopyFile[FileNameJoin[{$repoRoot, "GitLink", "PacletInfo.m"}], FileNameJoin[{$source, "PacletInfo.m"}]];
CopyDirectory[FileNameJoin[{$repoRoot, "GitLink", "Documentation"}], FileNameJoin[{$source, "Documentation"}]];
$built = CreateDirectory[];

Needs["PacletTools`"];
Print["Building the documentation with PacletTools ", First[PacletFind["PacletTools"]]["Version"], " in Wolfram ",
  $VersionNumber];
{$time, $result} = AbsoluteTiming[PacletTools`PacletDocumentationBuild[$source, $built]];
If[!MatchQ[$result, _Success], fail["the documentation build failed: ", $result]];
$counts = AssociationThread[{"Built", "Skipped", "Failed"},
  Lookup[$result[[2]], {"SuccessfulFilesCount", "SkippedFilesCount", "FailedFilesCount"}]];
Print["Built in ", Round[$time], " s: ", $counts];
If[$counts["Failed"] =!= 0, fail["pages failed to build: ",
  Keys[Select[$result["ProcessedFiles"], !MatchQ[#, _Success] &]]]];

$english = FileNameJoin[{$built, "GitLink", "Documentation", "English"}];
$pages = FileNames["*.nb", $english, Infinity];
If[$pages === {}, fail["no pages were built"]];

(* The label at the top left of each page has a LightDarkSwitched color, which Wolfram 14.2 introduced: earlier
   versions show an error box instead of the label. Give it the plain (light mode) color, which also reads well in dark
   mode. The page is parsed without being evaluated, and written only if evaluating it changes nothing else. *)
heldNotebook[file_] := Replace[
  Cases[ToExpression[ReadString[file], InputForm, HoldComplete], n_Notebook :> HoldComplete[n]],
  {{held_} :> held, _ :> fail["could not read ", file]}];
Scan[
  Function[page, Module[{held = heldNotebook[page], fixed, notebook},
    If[!FreeQ[held, LightDarkSwitched],
      fixed = held /. HoldPattern[LightDarkSwitched][color_, ___] :> color;
      notebook = ReleaseHold[fixed];
      If[(HoldComplete @@ {notebook}) =!= fixed || Export[page, notebook, "NB"] =!= page ||
          heldNotebook[page] =!= fixed,
        fail["could not replace the LightDarkSwitched colors of ", page]]]]],
  $pages];

(* Check the built pages *)

If[FileNames["*", FileNameJoin[{$english, "SearchIndex"}], Infinity] === {}, fail["no search index was built"]];
(* Wolfram 12 can't read this search index, but makes its own from the older index in Index on its first search. *)
If[FileNames["*", FileNameJoin[{$english, "Index"}], Infinity] === {},
  warn["no legacy index (Index) was built, so Wolfram 12 can't search the pages"]];
builtQ[kind_, name_] := FileExistsQ[FileNameJoin[{$english,
  Switch[kind, "ref", Sequence @@ {"ReferencePages", "Symbols"}, "guide", "Guides"], name <> ".nb"}]];
sourceQ[kind_, name_] := FileExistsQ[FileNameJoin[{$source, "Documentation", "English",
  Switch[kind, "ref", Sequence @@ {"ReferencePages", "Symbols"}, "guide", "Guides"], name <> ".nb"}]];
$problems = 0;
Do[
  Module[{text = ReadString[page], name = FileNameDrop[page, FileNameDepth[$english]]},
    If[StringContainsQ[text, "XXXX"], $problems++; Print["ERROR: ", name, " has a placeholder (XXXX)"]];
    If[StringContainsQ[text, "LightDarkSwitched"],
      $problems++; Print["ERROR: ", name, " has LightDarkSwitched, which Wolfram 14.1 and earlier don't have"]];
    Scan[
      Replace[#, {
        {"GitLink", kind_, target_} :> Which[
          builtQ[kind, target], Null,
          (* a page that isn't built yet, such as one marked as future *)
          sourceQ[kind, target], warn[name, " links to ", kind, "/", target, ", which isn't built"],
          True, $problems++; Print["ERROR: ", name, " links to ", kind, "/", target, ", which doesn't exist"]],
        (* a System symbol; a GitLink symbol needs ButtonData -> "paclet:GitLink/ref/..." in its link *)
        {"ref", target_} /; Names["System`" <> target] === {} :>
          ($problems++; Print["ERROR: ", name, " links to ref/", target, ", which isn't a System symbol"]),
        _ -> Null}] &,
      DeleteDuplicates[StringSplit[
        StringCases[text, "\"paclet:" ~~ uri : Shortest[Except["\""] ..] ~~ ("\"" | "#") :> uri], "/"]]]],
  {page, $pages}];
If[$problems > 0, fail[$problems, " problems in the built pages"]];

(* Write the result *)

$destination = FileNameJoin[{$output, "Documentation"}];
If[DirectoryQ[$destination], DeleteDirectory[$destination, DeleteContents -> True]];
If[!DirectoryQ[$output], CreateDirectory[$output, CreateIntermediateDirectories -> True]];
CopyDirectory[FileNameJoin[{$built, "GitLink", "Documentation"}], $destination];
Print["Wrote ", Length[$pages], " pages and the search index to ", $destination];
