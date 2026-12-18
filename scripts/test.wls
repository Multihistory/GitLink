#!/usr/bin/env wolframscript
(* ::Package:: *)

(* Runs the GitLink tests in tests/*.wl.

   Usage:
     wolframscript -file scripts/test.wls                     tests the GitLink directory of this repository
     wolframscript -file scripts/test.wls GitLink-x.paclet    installs the paclet file and tests it
     wolframscript -file scripts/test.wls Commit Tag          runs only tests/Commit.wl and tests/Tag.wl

   (or WolframKernel -script scripts/test.wls ...). Exits with 1 if a test fails, if a test file can't be read to the
   end (e.g., for a syntax error), or if GitLink could not be loaded.
   If the environment variable GITLINK_TEST_PASSED_FILE is set, it also writes that file when all the tests pass, so
   that CI doesn't depend on the exit status alone, which old versions of wolframscript may not pass on.
   tests/ResetRepo.wl compares GitResetRepo with git reset where git 2.24 or later is installed (some of the comparisons
   need 2.32), and skips the comparisons otherwise. If GITLINK_TEST_REQUIRE_GIT is 1, a missing or older git fails a
   test instead (CI sets it for the tests in Wolfram 15.0, whose image it installs git in). *)

$repoRoot = ParentDirectory[DirectoryName[$InputFileName]];
(* wolframscript passes the script name first. WolframKernel -script leaves $ScriptCommandLine empty, and the
   arguments follow the script in $CommandLine. *)
$arguments = Which[
  MatchQ[$ScriptCommandLine, {first_String, ___} /; FileNameTake[first] === FileNameTake[$InputFileName]],
    Rest[$ScriptCommandLine],
  $ScriptCommandLine =!= {},
    $ScriptCommandLine,
  True,
    Replace[$CommandLine, {{___, "-script", _, rest___} :> {rest}, _ -> {}}]
];
$pacletFiles = Select[$arguments, StringEndsQ[".paclet"]];
$testNames = Complement[$arguments, $pacletFiles];

fail[message_] := (Print["ERROR: ", message]; Exit[1]);

(* Run with a home directory of its own, so that the user's git configuration (or the lack of one, as in CI) doesn't
   change the results. libgit2 reads these variables when the library is loaded. It doesn't honour
   GIT_CONFIG_NOSYSTEM here, so the settings a system configuration may change are set explicitly. *)
$testHome = CreateDirectory[];
(* CI runs the tests as root in a container, on a checkout which another user may own, and libgit2 refuses to open a
   repo of another user (GIT_EOWNER) unless git's safe.directory setting lists it. List the directories the tests
   open from the checkout, rather than "*", so that the tests can check that other repos are still refused. libgit2
   compares a listed directory to the working directory of a repo (the git directory of a bare one) exactly, with
   symbolic links resolved and with "/" as the separator. *)
$safeDirectories = AbsoluteFileName /@ {
  $repoRoot,
  FileNameJoin[{$repoRoot, "tests", "repos", "testrepo"}],
  FileNameJoin[{$repoRoot, "tests", "repos", "testrepo", ".gitted"}]};
If[$OperatingSystem === "Windows", $safeDirectories = StringReplace[$safeDirectories, "\\" -> "/"]];
gitConfigString[s_String] := "\"" <> StringReplace[s, {"\\" -> "\\\\", "\"" -> "\\\""}] <> "\"";
Export[FileNameJoin[{$testHome, ".gitconfig"}],
  "[user]\n\tname = GitLink Tests\n\temail = gitlink-tests@example.com\n" <>
  "[init]\n\tdefaultBranch = master\n[core]\n\tautocrlf = false\n" <>
  "[safe]\n" <> StringJoin[("\tdirectory = " <> gitConfigString[#] <> "\n")& /@ $safeDirectories], "Text"];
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

(* Prints the failures in the TestReport of a test file, and gives how many there are. A file that didn't run to the
   end counts as a failure: in Wolfram 12, a file with a syntax error gives a report with no failed tests and an
   event such as {date, message} in its "TestResults" (later versions give one with no results). *)
reportFailures[file_, report_] :=
  Module[{results = Values[report["TestResults"]], failures = report["TestsFailedCount"], events = 0},
    Do[
      Which[
        !StringQ[result["Outcome"]],
          events++;
          Print["FAILED: ", ToString[result, InputForm]],
        result["Outcome"] =!= "Success",
          Print["FAILED (", result["Outcome"], "): ", result["TestID"]];
          Print["  input:    ", ToString[result["Input"], InputForm]];
          Print["  expected: ", ToString[result["ExpectedOutput"], InputForm]];
          Print["  actual:   ", ToString[result["ActualOutput"], InputForm]];
          If[result["ExpectedMessages"] =!= result["ActualMessages"],
            Print["  messages: ", ToString[result["ActualMessages"], InputForm]]]
      ],
      {result, results}];
    Print[FileBaseName[file], ": ", report["TestsSucceededCount"], " passed, ", failures, " failed"];
    Which[
      Length[results] == 0,
        Print["FAILED: no tests ran"]; failures++,
      failures == 0 && (events > 0 || report["AllTestsSucceeded"] =!= True || TrueQ[Quiet[report["Aborted"]]]),
        Print["FAILED: ", FileBaseName[file], " did not run to the end"]; failures++
    ];
    failures
  ];

$failed = 0;
(* The tests make their repos in fixed directories under $TemporaryDirectory, so give each run a $TemporaryDirectory of
   its own, so that runs at the same time (in different Wolfram versions, say) don't share them. *)
$runDirectory = CreateDirectory[];
$scratchDirectories = {$testHome, $runDirectory};

(* Check that a test file with a syntax error counts as failed in this Wolfram version, as a test that uses newer
   syntax would otherwise be skipped silently. *)
With[{file = FileNameJoin[{$runDirectory, "SyntaxError.wl"}]},
  Export[file, "VerificationTest[1, 1]\n\nVerificationTest[f[1, ]\n", "Text"];
  If[Block[{Print}, reportFailures[file, Quiet[TestReport[file]]]] == 0,
    fail["a test file with a syntax error does not count as failed"]];
  DeleteFile[file]];

Block[{$TemporaryDirectory = $runDirectory}, Do[
  Print["\n=== ", FileBaseName[file]];
  (* Run each file in an empty directory, so that it can't change the checkout. *)
  AppendTo[$scratchDirectories, CreateDirectory[]];
  SetDirectory[Last[$scratchDirectories]];
  $directoryStackDepth = Length[DirectoryStack[]];
  report = TestReport[file];
  (* Undo the SetDirectory calls a failed test may have left. *)
  While[Length[DirectoryStack[]] >= $directoryStackDepth, ResetDirectory[]];
  $failed += reportFailures[file, report],
  {file, $testFiles}]];

(* Remove the directories the tests ran in. *)
Quiet[DeleteDirectory[#, DeleteContents -> True]& /@ $scratchDirectories];

Print[];
If[$failed > 0, Print[$failed, " failed."]; Exit[1]];
Print["All tests passed."];
With[{passedFile = Environment["GITLINK_TEST_PASSED_FILE"]},
  If[StringQ[passedFile] && passedFile =!= "", Export[passedFile, "All tests passed.\n", "Text"]]];
Exit[0]
