#!/usr/bin/env wolframscript
(* ::Package:: *)

(* Runs the GitLink tests in tests/*.wl.

   Usage:
     wolframscript -file scripts/test.wls                     tests the GitLink directory of this repository
     wolframscript -file scripts/test.wls GitLink-x.paclet    installs the paclet file and tests it
     wolframscript -file scripts/test.wls -- Commit Tag        tests only tests/Commit.wl and tests/Tag.wl

   Exits with 1 if a test fails, or if GitLink could not be loaded. *)

$repoRoot = ParentDirectory[DirectoryName[$InputFileName]];
$arguments = Rest[$ScriptCommandLine];
{$pacletFiles, $testNames} = Replace[
  SplitBy[$arguments, # === "--" &],
  {
    {files___, {"--"}, names_ : {}} :> {Flatten[{files}], names},
    {files_} :> {files, {}},
    {} -> {{}, {}}
  }];

fail[message_] := (Print["ERROR: ", message]; Exit[1]);

(* Load GitLink, from the given paclet file if there is one. *)

If[$pacletFiles =!= {},
  $paclet = Quiet[PacletInstall[First[$pacletFiles], ForceVersionInstall -> True]];
  If[!MatchQ[$paclet, _PacletObject], fail[{"could not install", First[$pacletFiles], $paclet}]];
  $expectedLocation = $paclet["Location"],
  (* else *)
  PacletDirectoryLoad[FileNameJoin[{$repoRoot, "GitLink"}]];
  $expectedLocation = FileNameJoin[{$repoRoot, "GitLink"}]
];

Needs["GitLink`"];
If[!AssociationQ[$GitLibraryInformation], fail[{"could not load the GitLink library", $GitLibraryInformation}]];
$loaded = First[PacletFind["GitLink"], Missing[]];
Print["Wolfram Language ", $Version];
Print["GitLink ", $loaded["Version"], " from ", $loaded["Location"]];
Print["Library: ", $GitLibraryInformation];
If[!StringStartsQ[$GitLibraryInformation["Location"], $expectedLocation],
  fail[{"the library was loaded from", $GitLibraryInformation["Location"], "rather than", $expectedLocation}]];

(* Run the tests. *)

$GitLinkTestDirectory = FileNameJoin[{$repoRoot, "tests"}];
$testFiles = If[$testNames === {},
  FileNames["*.wl", $GitLinkTestDirectory],
  FileNameJoin[{$GitLinkTestDirectory, # <> ".wl"}] & /@ $testNames
];

$failed = 0;
Do[
  Print["\n=== ", FileBaseName[file]];
  SetDirectory[$GitLinkTestDirectory];
  report = TestReport[file];
  ResetDirectory[];
  results = Values[report["TestResults"]];
  Do[
    If[result["Outcome"] =!= "Success",
      Print["FAILED (", result["Outcome"], "): ", result["TestID"]];
      Print["  input:    ", ToString[result["Input"], InputForm]];
      Print["  expected: ", ToString[result["ExpectedOutput"], InputForm]];
      Print["  actual:   ", ToString[result["ActualOutput"], InputForm]];
      If[result["ExpectedMessages"] =!= result["ActualMessages"],
        Print["  messages: ", ToString[result["ActualMessages"], InputForm]]]
    ],
    {result, results}];
  Print[FileBaseName[file], ": ", report["TestsSucceededCount"], " passed, ", report["TestsFailedCount"], " failed"];
  $failed += report["TestsFailedCount"];
  If[Length[results] == 0, Print["FAILED: no tests ran"]; $failed++],
  {file, $testFiles}];

Print[];
If[$failed > 0, Print[$failed, " failed."]; Exit[1], Print["All tests passed."]; Exit[0]]
