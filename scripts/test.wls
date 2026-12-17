#!/usr/bin/env wolframscript
(* ::Package:: *)

(* Runs the GitLink tests in tests/*.wl.

   Usage:
     wolframscript -file scripts/test.wls                     tests the GitLink directory of this repository
     wolframscript -file scripts/test.wls GitLink-x.paclet    installs the paclet file and tests it
     wolframscript -file scripts/test.wls Commit Tag          runs only tests/Commit.wl and tests/Tag.wl

   (or WolframKernel -script scripts/test.wls ...). Exits with 1 if a test fails, or if GitLink could not be loaded. *)

$repoRoot = ParentDirectory[DirectoryName[$InputFileName]];
(* wolframscript passes the script name first, but WolframKernel -script doesn't. *)
$arguments = If[MatchQ[$ScriptCommandLine, {first_String, ___} /; FileNameTake[first] === FileNameTake[$InputFileName]],
  Rest[$ScriptCommandLine],
  $ScriptCommandLine
];
$pacletFiles = Select[$arguments, StringEndsQ[".paclet"]];
$testNames = Complement[$arguments, $pacletFiles];

fail[message_] := (Print["ERROR: ", message]; Exit[1]);

(* Run with a home directory of its own, so that the user's git configuration (or the lack of one, as in CI) doesn't
   change the results. libgit2 reads these variables when the library is loaded. *)
$testHome = CreateDirectory[];
Export[FileNameJoin[{$testHome, ".gitconfig"}],
  "[user]\n\tname = GitLink Tests\n\temail = gitlink-tests@example.com\n", "Text"];
SetEnvironment[{
  "HOME" -> $testHome,
  "XDG_CONFIG_HOME" -> FileNameJoin[{$testHome, ".config"}],
  "GIT_CONFIG_NOSYSTEM" -> "1"
}];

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
  (* Run each file in an empty directory, so that it can't change the checkout. *)
  SetDirectory[CreateDirectory[]];
  $directoryStackDepth = Length[DirectoryStack[]];
  report = TestReport[file];
  (* Undo the SetDirectory calls a failed test may have left. *)
  While[Length[DirectoryStack[]] >= $directoryStackDepth, ResetDirectory[]];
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
