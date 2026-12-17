(* ::Package:: *)

BeginTestSection["Push"]


Needs["GitLink`"];
$TestRepos = FileNameJoin[{If[StringQ[$GitLinkTestDirectory], $GitLinkTestDirectory, NotebookDirectory[]], "repos"}];
$RepoDirectory = FileNameJoin[{$TemporaryDirectory, "PushTestRepo"}];
$LocalDestRepoDir = FileNameJoin[{$TemporaryDirectory, "DestRepo"}];
(* A local bare repository, reached through a file:// URL rather than by path, stands in for a remote server. *)
$RemoteDestRepoDir = FileNameJoin[{$TemporaryDirectory, "RemoteDestRepo"}];
$RemoteDestRepoURI = "file://" <> If[$OperatingSystem === "Windows", "/", ""] <> StringReplace[$RemoteDestRepoDir, "\\" -> "/"];
Quiet[DeleteDirectory[$RemoteDestRepoDir, DeleteContents->True]];
GitClose[GitInit[$RemoteDestRepoDir, "Bare"->True]];
Quiet[DeleteDirectory[$RepoDirectory, DeleteContents->True]];
$Repo = GitClone[FileNameJoin[{$TestRepos, "testrepo", ".gitted"}], $RepoDirectory];
Quiet[DeleteDirectory[$LocalDestRepoDir, DeleteContents->True]];


VerificationTest[
	GitRepoQ[$RepoDirectory] && AssociationQ[GitProperties[$Repo]]
]


(* ::Text:: *)
(*Push to an empty local repo*)


VerificationTest[
	repo2 = GitInit[$LocalDestRepoDir, "Bare"->True];
	GitAddRemote[$Repo, "localdest", $LocalDestRepoDir];

	GitPush[$Repo, "localdest", "refs/heads/master:refs/heads/master"]
	&& GitSHA[$Repo, "master"] === GitSHA[repo2, "master"]
]
GitClose[repo2]


(* ::Text:: *)
(*Push to a remote repo (force push to a known state)*)


VerificationTest[
	GitAddRemote[$Repo, "remotedest", $RemoteDestRepoURI];

	GitPush[$Repo, "remotedest","+refs/heads/master:refs/heads/master"]
	&& GitSHA[$Repo, "master"] === GitSHA[$Repo, "remotedest/master"]
]
sha = GitSHA[$Repo, "master"];


(* ::Text:: *)
(*Push a normal commit*)


VerificationTest[
	commit = GitCommit[$Repo, "push unit test",
				GitProperties[ToGitObject[$Repo,"master"]]["Tree"], {"master"}];
	GitPush[$Repo, "remotedest","refs/heads/master:refs/heads/master"]
	&& GitSHA[commit] === GitSHA[$Repo, "remotedest/master"]
]


(* ::Text:: *)
(*Force push back to previous state*)


VerificationTest[
	GitCheckoutReference[$Repo, sha];
	GitPush[$Repo, "remotedest", "+HEAD:refs/heads/master"]
	&& sha === GitSHA[$Repo, "remotedest/master"]
]


GitClose[$Repo];
DeleteDirectory[$RepoDirectory, DeleteContents->True];
Quiet[DeleteDirectory[$LocalDestRepoDir, DeleteContents->True]];
Quiet[DeleteDirectory[$RemoteDestRepoDir, DeleteContents->True]];


EndTestSection[]
