(* ::Package:: *)

(* Tests of how GitAdd and GitReset compare paths with 8.3 short names (such as C:\Users\RUNNER~1\...) with the working
   directory, which libgit2 gives in long form on Windows. The library's GitLongPathName expands short names only on
   Windows, where tests/WindowsPathsTest.cpp tests it. Here the Windows code is turned on and given a mock of it, so that
   these tests run on every platform. *)

BeginTestSection["WindowsPaths"]


Needs["GitLink`"];
$WindowsPathsTestDirectory = FileNameJoin[{$TemporaryDirectory, "windows-paths-tests"}];
Quiet[DeleteDirectory[$WindowsPathsTestDirectory, DeleteContents -> True]];
CreateDirectory[$WindowsPathsTestDirectory];

(* The mock: the short names of a file system, and the long names they stand for. GetLongPathNameW expands them only in
   the part of a path that exists, so names that aren't here, such as NEWFIL~1.TXT, stand for files that don't exist
   (yet). The library only gets absolute paths with backslashes (from windowsAbsolutePath): it gives back any other path
   as it is, as the library does when it can't expand a path. *)
$longNames = <|"RUNNER~1" -> "runneradmin", "LONGRE~1" -> "Long Repository Name", "LONGDI~1" -> "Long Directory Name",
	"LONGFI~1.TXT" -> "Long File Name.txt", "REPOSI~1" -> "Repository"|>;
$mockCalls = {};
mockLongPathName[path_String] := (
	AppendTo[$mockCalls, path];
	If[StringContainsQ[path, "/"] || !StringMatchQ[path, ((LetterCharacter ~~ ":\\") | "\\\\") ~~ ___],
		path,
		StringRiffle[Lookup[$longNames, ToUpperCase[#], #]& /@ StringSplit[path, "\\", All], "\\"]]
);
SetAttributes[withMock, HoldAll];
withMock[expr_] :=
	Block[{GitLink`Private`$shortPathNamesQ = True, GitLink`Private`longPathName = mockLongPathName}, expr];

(* Repos as GitOpen gives them on Windows, with the working directory in long form and with a trailing backslash. *)
$workingDirectory = "C:\\Users\\runneradmin\\AppData\\Local\\Temp\\Long Repository Name\\";
$repo = GitRepo[<|"BareQ" -> False, "GitDirectory" -> $workingDirectory <> ".git\\",
	"WorkingDirectory" -> $workingDirectory|>];
$uncRepo = GitRepo[<|"BareQ" -> False, "GitDirectory" -> "\\\\server\\share\\Repository\\.git\\",
	"WorkingDirectory" -> "\\\\server\\share\\Repository\\"|>];
relativePath[path_String, repo_:$repo] := withMock[GitLink`Private`repoRelativePath[repo, path, GitAdd]];


(* ::Subsection:: *)
(*Short names in absolute paths*)


(* ::Text:: *)
(*A short name above the working directory, or naming it, used to give GitAdd::outsiderepo or GitReset::outsiderepo.*)


VerificationTest[
	relativePath /@ {
		"C:\\Users\\RUNNER~1\\AppData\\Local\\Temp\\Long Repository Name\\a.txt",
		"C:\\Users\\RUNNER~1\\AppData\\Local\\Temp\\LONGRE~1\\sub\\a.txt",
		"C:\\Users\\runneradmin\\AppData\\Local\\Temp\\LONGRE~1\\a.txt",
		"C:\\Users\\runneradmin\\AppData\\Local\\Temp\\LONGRE~1",
		"C:\\Users\\RUNNER~1\\AppData\\Local\\Temp\\LONGRE~1\\"},
	{"a.txt", "sub\\a.txt", "a.txt", "*", "*"},
	{},
	TestID -> "windows-paths-short-names-above-working-directory"
]


(* ::Text:: *)
(*A short name below the working directory used to give a path that matched nothing, so that GitAdd silently returned {}.*)


VerificationTest[
	relativePath /@ {
		"C:\\Users\\runneradmin\\AppData\\Local\\Temp\\Long Repository Name\\LONGFI~1.TXT",
		"C:\\Users\\runneradmin\\AppData\\Local\\Temp\\Long Repository Name\\LONGDI~1\\LONGFI~1.TXT",
		"C:\\Users\\RUNNER~1\\AppData\\Local\\Temp\\LONGRE~1\\LONGDI~1\\"},
	{"Long File Name.txt", "Long Directory Name\\Long File Name.txt", "Long Directory Name\\"},
	{},
	TestID -> "windows-paths-short-names-below-working-directory"
]


VerificationTest[
	relativePath /@ {
		"C:/Users/RUNNER~1/AppData/Local/Temp/LONGRE~1/LONGDI~1/a.txt",
		"C:\\Users/RUNNER~1\\AppData/Local\\Temp/LONGRE~1\\a.txt",
		"C:\\Users\\\\RUNNER~1\\AppData\\.\\Local\\Temp\\..\\Temp\\LONGRE~1\\a.txt"},
	{"Long Directory Name\\a.txt", "a.txt", "a.txt"},
	{},
	TestID -> "windows-paths-separators-and-dots"
]


(* ::Text:: *)
(*Windows paths are compared ignoring case, the drive letter's too.*)


VerificationTest[
	{
		relativePath["c:\\users\\RUNNER~1\\appdata\\local\\temp\\longre~1\\A.txt"],
		relativePath["C:\\USERS\\RUNNER~1\\APPDATA\\LOCAL\\TEMP\\LONGRE~1\\LONGDI~1\\A.TXT"],
		relativePath["c:\\Users\\runneradmin\\AppData\\Local\\Temp\\LONGRE~1\\a.txt",
			GitRepo[<|"WorkingDirectory" -> "c:\\users\\runneradmin\\appdata\\local\\temp\\long repository name\\"|>]]},
	{"A.txt", "Long Directory Name\\A.TXT", "a.txt"},
	{},
	TestID -> "windows-paths-drive-letter-case"
]


VerificationTest[
	{
		relativePath["\\\\server\\share\\REPOSI~1\\a.txt", $uncRepo],
		relativePath["//server/share/REPOSI~1/LONGDI~1/a.txt", $uncRepo],
		relativePath["\\\\SERVER\\Share\\reposi~1", $uncRepo],
		relativePath["LONGDI~1\\a.txt", $uncRepo]},
	{"a.txt", "Long Directory Name\\a.txt", "*", "Long Directory Name\\a.txt"},
	{},
	TestID -> "windows-paths-unc"
]


(* ::Text:: *)
(*Paths of files that don't exist yet (or any more): only the part that exists is expanded.*)


VerificationTest[
	relativePath /@ {
		"C:\\Users\\RUNNER~1\\AppData\\Local\\Temp\\LONGRE~1\\NEWFIL~1.TXT",
		"C:\\Users\\RUNNER~1\\AppData\\Local\\Temp\\LONGRE~1\\new\\NEWFIL~1.TXT",
		"C:\\Users\\runneradmin\\AppData\\Local\\Temp\\Long Repository Name\\LONGDI~1\\new\\NEWFIL~1.TXT"},
	{"NEWFIL~1.TXT", "new\\NEWFIL~1.TXT", "Long Directory Name\\new\\NEWFIL~1.TXT"},
	{},
	TestID -> "windows-paths-nonexistent"
]


(* ::Subsection:: *)
(*Short names in relative paths*)


(* ::Text:: *)
(*Relative paths are relative to the working directory. Those without short names, and those that are outside the working directory even in long form, are kept as they are, as before.*)


VerificationTest[
	relativePath /@ {"LONGDI~1\\LONGFI~1.TXT", "LONGDI~1/new.txt", ".\\LONGDI~1\\..\\LONGDI~1\\NEWFIL~1.TXT",
		"LONGFI~1.TXT", "a.txt", "sub/a.txt", "*", "LONGDI~1/*.txt", "~$report.docx", "..\\LONGDI~1\\a.txt", ""},
	{"Long Directory Name\\Long File Name.txt", "Long Directory Name\\new.txt", "Long Directory Name\\NEWFIL~1.TXT",
		"Long File Name.txt", "a.txt", "sub/a.txt", "*", "Long Directory Name\\*.txt", "~$report.docx",
		"..\\LONGDI~1\\a.txt", ""},
	{},
	TestID -> "windows-paths-relative"
]


(* ::Text:: *)
(*The library gets absolute paths with backslashes, without "." and ".." components.*)


VerificationTest[
	Block[{$mockCalls = {}},
		relativePath /@ {"LONGDI~1/./x", "C:/Users/RUNNER~1/AppData/Local/Temp/LONGRE~1/sub/../a.txt"};
		$mockCalls],
	{"C:\\Users\\runneradmin\\AppData\\Local\\Temp\\Long Repository Name\\LONGDI~1\\x",
		"C:\\Users\\RUNNER~1\\AppData\\Local\\Temp\\LONGRE~1\\a.txt"},
	{},
	TestID -> "windows-paths-library-arguments"
]


(* ::Subsection:: *)
(*Paths outside the working directory*)


(* ::Text:: *)
(*An absolute path outside the working directory, in long form too, still gives outsiderepo, with the path as it was given.*)


VerificationTest[
	relativePath["C:\\Users\\RUNNER~1\\AppData\\Local\\Temp\\other\\a.txt"],
	"C:\\Users\\RUNNER~1\\AppData\\Local\\Temp\\other\\a.txt",
	{GitAdd::outsiderepo},
	TestID -> "windows-paths-outside-working-directory"
]


(* ::Subsection:: *)
(*GitAdd and GitReset*)


VerificationTest[
	Block[{GL`GitAddRemovePath = List},
		withMock[{
			GitAdd[$repo, "C:\\Users\\RUNNER~1\\AppData\\Local\\Temp\\LONGRE~1\\LONGFI~1.TXT"],
			GitReset[$repo, {"LONGDI~1\\a.txt", "C:/Users/runneradmin/AppData/Local/Temp/LONGRE~1/b.txt"}],
			GitAdd[$repo, All, "Force" -> True],
			GitReset[$repo, "C:\\Users\\RUNNER~1\\other.txt"]}]],
	{
		{$workingDirectory <> ".git\\", "Long File Name.txt", "GitAdd", False},
		{$workingDirectory <> ".git\\", "Long Directory Name\\a.txt", "GitReset", False,
			$workingDirectory <> ".git\\", "b.txt", "GitReset", False},
		{$workingDirectory <> ".git\\", "*", "GitAdd", True},
		{$workingDirectory <> ".git\\", "C:\\Users\\RUNNER~1\\other.txt", "GitReset", False}},
	{GitReset::outsiderepo},
	TestID -> "windows-paths-add-reset"
]


(* ::Subsection:: *)
(*Off Windows*)


(* ::Text:: *)
(*Off Windows, there are no short names: the library gives back any path, and GitAdd and GitReset don't ask it, so a directory that is called LONGDI~1 is just that.*)


VerificationTest[
	If[$OperatingSystem === "Windows",
		{True, {}, True},
		Module[{calls = {}},
			{
				GitLink`Private`$shortPathNamesQ === False &&
					GitLink`Private`longPathName["C:\\PROGRA~1\\LONGDI~1/x"] === "C:\\PROGRA~1\\LONGDI~1/x" &&
					GL`GitLongPathName["/tmp/LONGDI~1/LONGFI~1.TXT"] === "/tmp/LONGDI~1/LONGFI~1.TXT" &&
					GL`GitLongPathName[""] === "",
				Block[{GitLink`Private`longPathName = (AppendTo[calls, #]; #)&},
					GitLink`Private`repoRelativePath[$repo, "LONGDI~1\\a.txt", GitAdd];
					calls],
				GL`GitLongPathName[{"C:\\PROGRA~1"}] === $Failed}]],
	{True, {}, True},
	{},
	TestID -> "windows-paths-off-windows"
]


VerificationTest[
	If[$OperatingSystem === "Windows",
		{{"LONGDI~1/a.txt"}, {"LONGDI~1/a.txt"}, {"LONGDI~1/a.txt"}, {}},
		Module[{dir = FileNameJoin[{$WindowsPathsTestDirectory, "LONGRE~1"}], repo, file, result},
			repo = GitInit[dir];
			CreateDirectory[FileNameJoin[{dir, "LONGDI~1"}]];
			file = FileNameJoin[{dir, "LONGDI~1", "a.txt"}];
			Export[file, "a", "Text"];
			result = {GitAdd[repo, file], GitStatus[repo]["IndexNew"], GitReset[repo, "LONGDI~1/a.txt"],
				GitStatus[repo]["IndexNew"]};
			GitClose[repo];
			result]],
	{{"LONGDI~1/a.txt"}, {"LONGDI~1/a.txt"}, {"LONGDI~1/a.txt"}, {}},
	{},
	TestID -> "windows-paths-tilde-names-off-windows"
]


Quiet[DeleteDirectory[$WindowsPathsTestDirectory, DeleteContents -> True]];


EndTestSection[]
