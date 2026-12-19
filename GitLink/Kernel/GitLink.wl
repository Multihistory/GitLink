(* ::Package:: *)

(* ::Section:: *)
(*Implementation*)


(* ::Subsection::Closed:: *)
(*Package header*)


BeginPackage["GitLink`"];

(* Before $GitCredentialsFile was exported, setting it before loading GitLink created Global`$GitCredentialsFile. Take
   over its value, and remove it before GitLink`$GitCredentialsFile is created, which would otherwise give a shdw
   message. *)
If[NameQ["Global`$GitCredentialsFile"],
	GitLink`Private`$globalCredentialsFile = Symbol["Global`$GitCredentialsFile"];
	Quiet[Remove["Global`$GitCredentialsFile"]]];


$GitLibraryPath;
$GitLibraryInformation;
$GitCredentialsFile;
InitializeGitLibrary;

GitRepoQ;
GitRemoteQ;
GitBranchQ;
GitCommitQ;
GitProperties;
GitStatus;
GitSHA;
GitRange;
GitAheadBehind;
GitSignature;
GitType;
ToGitObject;

GitRepo;
GitRepos;
GitObject;
GitOpen;
GitClose;
GitClone;
GitInit;
GitFetch;
GitCommit;
GitPush;
GitCherryPick;
GitMerge;
GitMergeBase;
GitPull;
GitAdd;
GitReset;
GitResetRepo;
GitCreateBranch;
GitDeleteBranch;
GitMoveBranch;
GitCreateTag;
GitDeleteTag;
GitUpstreamBranch;
GitSetUpstreamBranch;
GitAddRemote;
GitDeleteRemote;
GitCheckoutReference;
GitGraph;

GitExpandTree;
GitWriteTree;
GitReadBlob;
GitWriteBlob;
GitFileBlob;

GitRepoList;
ManageGitRepoList;

ViewConflict;
ShowRepoViewer;


(* Usage messages, in the order of the declarations above. *)

$GitLibraryPath::usage = "$GitLibraryPath is a directory, or a list of directories, in which InitializeGitLibrary \
looks for the GitLink library before it looks in the GitLink paclet. A value set before GitLink is loaded is kept.";

$GitLibraryInformation::usage = "$GitLibraryInformation gives an association with information about the GitLink \
library that is loaded, such as its \"Location\", the \"VersionString\" of libgit2 and the libgit2 \"Features\".";

InitializeGitLibrary::usage = "InitializeGitLibrary[] loads the GitLink library from the first directory in \
$GitLibraryPath that has it, or else from the LibraryResources directory of the GitLink paclet, and returns $Failed \
if the library can't be found or loaded. Loading GitLink calls it.";

GitRepoQ::usage = "GitRepoQ[path] gives True if path is the top-level directory of a git repository that GitLink \
can open, and False otherwise.";

GitRemoteQ::usage = "GitRemoteQ[repo, remote] gives True if remote is the name of a remote of the GitRepo repo, and \
False otherwise.";

GitBranchQ::usage = "GitBranchQ[repo, branch] gives True if branch is the name of a local branch of repo, and False \
otherwise.\nGitBranchQ[repo, \"HEAD\"] gives True if HEAD is on a local branch, and False if it is detached.";

GitCommitQ::usage = "GitCommitQ[repo, ref] gives True if ref, a branch, tag, SHA or other revision, is a commit in \
repo, and False otherwise.\nGitCommitQ[obj] gives True if the GitObject obj is a commit, and False otherwise.";

GitProperties::usage = "GitProperties[obj] gives an association of the properties of obj, a GitRepo or GitObject.\n\
GitProperties[obj, prop] gives the property prop of obj.\n\
GitProperties[obj, {prop1, prop2, ...}] gives a list of properties.\n\
GitProperties[obj, \"Properties\"] gives the names of the properties of obj.\n\
GitProperties[obj, \"Panel\"] gives a panel that shows the properties of obj.\n\
GitProperties[obj, All] is equivalent to GitProperties[obj].";

GitStatus::usage = "GitStatus[repo] gives an association that lists the files of repo which are new, modified, \
deleted or conflicted in its working tree or index, under keys such as \"Modified\" and \"IndexNew\".\n\
GitStatus[repo, key] gives the list under key.\n\
GitStatus[repo, {key1, key2, ...}] gives the lists under several keys.\n\
GitStatus[repo, \"Properties\"] gives the keys.\n\
GitStatus[repo, All] is equivalent to GitStatus[repo].";

GitSHA::usage = "GitSHA[repo, ref] gives the SHA of the commit which ref, a branch, tag or other revision, resolves to \
in repo, or $Failed if it doesn't resolve to a commit.\nGitSHA[obj] gives the SHA of the GitObject obj.";

GitRange::usage = "GitRange[repo, ref] gives a list of the commit which ref resolves to and all of its ancestors, as \
GitObject expressions.\nGitRange[repo, ref1, ref2, ...] gives the commits which are any of the refi or their \
ancestors.\nGitRange[repo, ..., Except[ref], ...] leaves out ref and its ancestors.";

GitAheadBehind::usage = "GitAheadBehind[repo, local, upstream] gives {ahead, behind}: the number of commits in the \
history of local which aren't in that of upstream, and the number in that of upstream which aren't in that of local.\n\
GitAheadBehind[local, upstream] does the same when local or upstream is a GitObject, which gives the repository.";

GitSignature::usage = "GitSignature[] gives the signature that commits get by default, an association with the \
\"Name\" and \"Email\" of the user set in the global git configuration and the current \"TimeStamp\".\n\
GitSignature[repo] gives the default signature for repo, which also uses the configuration of repo.\n\
GitSignature[repo, ref] gives the author signature of the commit ref.\n\
GitSignature[repo, ref, \"Author\"] or GitSignature[repo, ref, \"Committer\"] gives the author or committer \
signature of the commit ref.";

GitType::usage = "GitType[obj] gives the type of the object which the GitObject obj refers to, such as \"Commit\", \
\"Tree\", \"Blob\" or \"Tag\", or None if obj doesn't refer to an object.";

ToGitObject::usage = "ToGitObject[repo, ref] gives a GitObject for the object which ref, a branch, tag, SHA, \
abbreviated SHA or other revision, resolves to in repo, or $Failed if it doesn't resolve.\n\
ToGitObject[repo, obj] gives the GitObject obj, which must be in repo.";

GitRepo::usage = "GitRepo[assoc] represents a git repository which GitLink has opened, as GitOpen, GitInit and \
GitClone return it.\nGitRepo[assoc][prop] gives the property prop of the repository, as GitProperties does.";

GitRepos::usage = "GitRepos[] gives a list of rules path -> repo for the repositories which are open, where repo is \
a GitRepo.\nGitRepos[pattern] gives the rules whose path matches the string pattern pattern.";

GitObject::usage = "GitObject[sha, repo] represents the git object with the SHA sha, such as a commit, tree, blob or \
tag, in the GitRepo repo.\nGitObject[sha, repo][prop] gives the property prop of the object, as GitProperties does.";

GitOpen::usage = "GitOpen[path] opens the git repository at path and returns a GitRepo object, or $Failed if it \
can't be opened.";

GitClose::usage = "GitClose[repo] closes the GitRepo repo and releases the resources which GitLink holds for it.";

GitClone::usage = "GitClone[uri] clones the git repository at uri, a URL, an scp-like SSH address or a path, into a \
new directory in the current directory which is named after the repository, and returns a GitRepo object.\n\
GitClone[uri, path] clones the repository into the directory path.";

GitInit::usage = "GitInit[path] creates a git repository in the directory path, creating the directory if needed, \
and returns a GitRepo object.";

GitFetch::usage = "GitFetch[repo, remote] fetches the branches and tags of the remote named remote into repo, and \
updates the remote-tracking branches of repo. It gives True if it succeeds and False otherwise.";

GitCommit::usage = "GitCommit[repo, message] commits the index of repo with the log message message onto HEAD, and \
returns the new commit as a GitObject.\n\
GitCommit[repo, message, tree] commits the tree tree, a GitObject or Automatic for the index, onto HEAD.\n\
GitCommit[repo, message, tree, parent] commits tree with the parent parent, and moves parent to the new commit if \
it is HEAD or a local branch.\n\
GitCommit[repo, message, tree, {parent1, parent2, ...}] commits tree with several parents, or with none for {} or \
None, and moves parent1 if it is HEAD or a local branch.";

GitPush::usage = "GitPush[repo, remote, refspec] pushes the references given by the git refspec refspec, such as \
\"refs/heads/master\" or \"refs/heads/local:refs/heads/remote\", to the remote named remote. It gives True if it \
succeeds and False otherwise.";

GitCherryPick::usage = "GitCherryPick[repo, commit, branch] applies the changes made by commit to the working tree \
and index of repo, without committing them, and gives True, also when some of them conflict and are left to resolve, \
or False if it fails. The argument branch is not used.\n\
GitCherryPick[repo, commit, onto, branch] creates a commit with the changes made by commit, and its message and \
author, whose parent is onto, points the branch branch to it, and returns it as a GitObject.";

GitMerge::usage = "GitMerge[repo, source] merges source, a branch, other reference or GitObject, into the branch \
which HEAD is on, updates the working tree and index, and returns the merge commit as a GitObject.\n\
GitMerge[repo, {source1, source2, ...}] merges several sources.\n\
GitMerge[repo, sources, dest] merges sources into the local branch dest, or makes a merge commit which no branch \
points to if dest is None.";

GitMergeBase::usage = "GitMergeBase[repo, ref1, ref2, ...] gives a common ancestor of the commits refi, as a \
GitObject, or None if they have none.\nGitMergeBase[obj1, obj2, ...] gives a common ancestor of the GitObject \
commits obji.";

GitPull::usage = "GitPull[repo] merges the upstream branch of the branch which HEAD is on into it, after fetching \
from the remote of the upstream branch, if it has one.\n\
GitPull[repo, remote] fetches from the remote named remote, and then merges the upstream branch.\n\
GitPull[repo, remote, branch] fetches from remote, and then merges its branch branch.\n\
GitPull[repo, remote, commit] fetches from remote, and then merges the GitObject commit.\n\
GitPull[repo, None, branch] merges the branch branch of repo without fetching.";

GitAdd::usage = "GitAdd[repo, path] adds the changes in the working tree of repo to the file or directory path, or \
the files matching the glob pattern path, to its index, and returns the list of files which it added.\n\
GitAdd[repo, {path1, path2, ...}] adds the changes to several paths.\n\
GitAdd[repo, All] adds all of the changes in the working tree.";

GitReset::usage = "GitReset[repo, path] resets the index entries of the file or directory path, or of the files \
matching the glob pattern path, to their versions in the HEAD commit of repo, and returns the list of files which \
it reset.\nGitReset[repo, {path1, path2, ...}] resets several paths.\nGitReset[repo, All] resets the whole index.";

GitResetRepo::usage = "GitResetRepo[repo, ref] moves the branch which HEAD is on in repo, or a detached HEAD, to the \
commit ref, a branch, tag, SHA or other revision, or a GitObject, resets the index to match it, and returns the commit \
as a GitObject, or None if ref is \"HEAD\" and HEAD has no commit yet.\nGitResetRepo[repo, ref, mode] moves the \
branch to ref, and resets the index with mode \"Mixed\", the index and the working tree with \"Hard\", or neither \
with \"Soft\", as git reset --mixed, --hard or --soft does.";

GitCreateBranch::usage = "GitCreateBranch[repo, branch] creates a local branch named branch at the HEAD commit of \
repo, and gives True if it succeeds and False otherwise.\n\
GitCreateBranch[repo, branch, ref] creates the branch at ref, a branch, tag, SHA or GitObject.";

GitDeleteBranch::usage = "GitDeleteBranch[repo, branch] deletes the local branch branch of repo, and gives Null if it \
succeeds and $Failed otherwise.";

GitMoveBranch::usage = "GitMoveBranch[branch, commit] moves the local branch branch of the repository of the \
GitObject commit to commit, and gives True if it succeeds and False otherwise.\n\
GitMoveBranch[\"HEAD\", commit] moves the branch which HEAD is on.\n\
GitMoveBranch[branch, commit, source] moves branch only if it points to the commit source.";

GitCreateTag::usage = "GitCreateTag[repo, tag] creates a lightweight tag named tag at the HEAD commit of repo, and \
returns the commit as a GitObject.\nGitCreateTag[repo, tag, ref] creates the tag at ref.\n\
GitCreateTag[repo, tag, ref, message] creates an annotated tag with the message message, and returns the tag \
object as a GitObject.";

GitDeleteTag::usage = "GitDeleteTag[repo, tag] deletes the tag tag from repo, and gives Null if it succeeds and \
$Failed otherwise.\nGitDeleteTag[repo, {tag1, tag2, ...}] deletes several tags.";

GitUpstreamBranch::usage = "GitUpstreamBranch[repo, branch] gives the name of the upstream branch of the local \
branch branch, such as \"origin/master\", or None if it has none.";

GitSetUpstreamBranch::usage = "GitSetUpstreamBranch[repo, branch, upstream] sets the upstream branch of the local \
branch branch to upstream, unless it already has another one, and gives True if it succeeds and False otherwise.";

GitAddRemote::usage = "GitAddRemote[repo, remote, uri] adds a remote named remote with the URL uri to repo, and \
returns an association of the remotes of repo.";

GitDeleteRemote::usage = "GitDeleteRemote[repo, remote] deletes the remote named remote, and its remote-tracking \
branches, from repo, and returns an association of the remaining remotes.";

GitCheckoutReference::usage = "GitCheckoutReference[repo, ref] checks out ref, a branch, tag, SHA or GitObject, into \
the working tree and index of repo, points HEAD to it, and returns the commit of HEAD as a GitObject. If ref names a \
branch of a remote but no local branch, it creates a local branch which tracks that branch.";

GitGraph::usage = "GitGraph[repo] gives a Graph of the commits in the history of HEAD in repo, a GitRepo or a path.\n\
GitGraph[repo, ref] gives a Graph of the history of ref.\n\
GitGraph[{commit1, commit2, ...}] gives a Graph of the GitObject commits commiti.";

GitExpandTree::usage = "GitExpandTree[obj] gives a list of associations which describe the entries of the tree obj, \
or of the tree of the commit or tag obj, with keys such as \"Name\", \"Object\" and \"FileMode\".\n\
GitExpandTree[obj, n] also gives the entries of subtrees, down to n levels.\n\
GitExpandTree[{obj1, obj2, ...}, ...] gives a list of the results for each obji.";

GitWriteTree::usage = "GitWriteTree[{entry1, entry2, ...}] writes a git tree object with the given entries, \
associations with the keys \"Object\", \"Name\" and \"FileMode\", and returns it as a GitObject.\n\
GitWriteTree[dataset] writes a tree with the entries in the Dataset dataset.";

GitReadBlob::usage = "GitReadBlob[blob] gives the contents of the GitObject blob as a string.\n\
GitReadBlob[blob, format] imports the contents in the given import format.\n\
GitReadBlob[blob, \"HeldExpressions\"] gives a list of the expressions in blob, each wrapped in HoldComplete.";

GitWriteBlob::usage = "GitWriteBlob[repo, string] writes string as a blob in repo, and returns the blob as a \
GitObject.\nGitWriteBlob[repo, expr, format] writes a blob with expr exported in the given export format.";

GitFileBlob::usage = "GitFileBlob[repo, ref, path] gives the blob of the file path, relative to the top-level \
directory of repo, in the commit ref, as a GitObject, or $Failed if there is no such file.";

GitRepoList::usage = "GitRepoList[] gives the list of repositories which ShowRepoViewer offers, as the front end \
stores it.\nGitRepoList[list] sets that list.\n\
GitRepoList[\"Flat\"] gives the paths in that list, without menus and labels.\n\
GitRepoList[\"Flat\", list] gives the paths in list.";

ManageGitRepoList::usage = "ManageGitRepoList[] opens a notebook with an input cell which sets the list of \
repositories which ShowRepoViewer offers, to edit it.";

ViewConflict::usage = "ViewConflict[conflict] shows the common ancestor, our version and their version of a \
conflicting file side by side, from the association conflict which GitMerge gives a conflict function.";

ShowRepoViewer::usage = "ShowRepoViewer[] opens a palette which shows the branches, status and history of a \
repository chosen from GitRepoList[].";

$GitCredentialsFile::usage = "$GitCredentialsFile is the private key file which GitLink uses to authenticate with \
remote repositories over SSH. With the default Automatic, the first of id_ed25519, id_ecdsa, id_rsa and id_dsa \
which exists in ~/.ssh is used.";


Begin["`Private`"];


(* ::Subsection::Closed:: *)
(*InitializeGitLibrary*)


(* Directories to look for the library in before this paclet's own. A value set before GitLink is loaded is kept. *)
If[!MatchQ[$GitLibraryPath, _String | _List], $GitLibraryPath = {}]


(* The LibraryResources directory of this paclet, so that its own library is loaded rather than that of another
   installed version of GitLink that FindLibrary may find first. *)
$pacletLibraryResources = If[StringQ[$InputFileName] && $InputFileName =!= "",
	{FileNameJoin[{DirectoryName[$InputFileName, 2], "LibraryResources", $SystemID}]},
	{}
];


(* Load functions from shared library, but noting which functions can have side effect
 * results on the repos, and triggering those functions to flush the cache on
 * GitProperties[_GitRepo] *)
glFunctionLoad[flushCache_?BooleanQ, name_String] := glFunctionLoad[flushCache, name, LinkObject, LinkObject];
glFunctionLoad[True, name_String, argTypes_, resultType_] :=
	With[{func = LibraryFunctionLoad[$GitLibrary, name, argTypes, resultType]},
		Module[{result},
			FlushRepoPropertiesCache[];
			result = func[##];
			FlushRepoPropertiesCache[];
			result
		]&
	];
glFunctionLoad[False, name_String, argTypes_, resultType_] :=
	LibraryFunctionLoad[$GitLibrary, name, argTypes, resultType];

(* Defined here rather than in Messages.wl, which is loaded after the library. *)
InitializeGitLibrary::libnotfound = "The GitLink library for `1` could not be found.";
InitializeGitLibrary::libload = "The GitLink library `1` could not be loaded.";

InitializeGitLibrary[] := 
Block[{path, libraryDirectories, $LibraryPath = $LibraryPath, libname, libfile},
	libraryDirectories = Join[Select[Flatten[{$GitLibraryPath}], StringQ], $pacletLibraryResources];
	$LibraryPath = Join[libraryDirectories, $LibraryPath];
	libname = "gitLink";
	libfile = libname <> Switch[$OperatingSystem, "Windows", ".dll", "MacOSX", ".dylib", _, ".so"];
	(* Look for the file itself first: FindLibrary can prefer the library of another installed GitLink paclet to
	   the directories in $LibraryPath. *)
	path = SelectFirst[FileNameJoin[{#, libfile}]& /@ libraryDirectories, FileExistsQ, FindLibrary[libname]];
	If[!StringQ[path],
		$GitLibrary=.;
		Message[InitializeGitLibrary::libnotfound, $SystemID];
		$Failed,
		
		(* If the library can't be loaded (e.g. it needs a newer OS), every function would fail. *)
		If[Head[LibraryFunctionLoad[path, "GitLibraryInformation", LinkObject, LinkObject]] =!= LibraryFunction,
			Message[InitializeGitLibrary::libload, path];
			Return[$Failed]];

		$GitLibrary = path;
		If[!StringQ[$GitCredentialsFile],
			$GitCredentialsFile = If[StringQ[$globalCredentialsFile], $globalCredentialsFile, Automatic]];
		(* A Global`$GitCredentialsFile is taken over only once, not again when $GitCredentialsFile was reset. *)
		Clear[$globalCredentialsFile];

		GL`GitLibraryInformation = glFunctionLoad[False, "GitLibraryInformation", LinkObject, LinkObject];
		GL`GitLongPathName = glFunctionLoad[False, "GitLongPathName"];

		GL`GitRepoQ = glFunctionLoad[False, "GitRepoQ"];
		GL`GitRemoteQ = glFunctionLoad[False, "GitRemoteQ"];
		GL`GitBranchQ = glFunctionLoad[False, "GitBranchQ"];
		GL`GitCommitQ = glFunctionLoad[False, "GitCommitQ"];

		GL`GitProperties = glFunctionLoad[False, "GitProperties"];
		GL`GitCommitProperties = glFunctionLoad[False, "GitCommitProperties"];
		GL`GitStatus = glFunctionLoad[False, "GitStatus"];
		GL`GitSHA = glFunctionLoad[False, "GitSHA"];
		GL`GitRange = glFunctionLoad[False, "GitRange"];
		GL`GitAheadBehind = glFunctionLoad[False, "GitAheadBehind"];
		GL`GitSignature = glFunctionLoad[False, "GitSignature"];
		GL`GitType = glFunctionLoad[False, "GitType"];
		GL`ToGitObject = glFunctionLoad[False, "ToGitObject"];

		GL`GitOpen = glFunctionLoad[True, "GitOpen"];
		GL`GitClose = glFunctionLoad[True, "GitClose"];
		GL`GitClone = glFunctionLoad[True, "GitClone"];
		GL`GitInit = glFunctionLoad[True, "GitInit"];
		GL`GitFetch = glFunctionLoad[True, "GitFetch"];
		GL`GitCommit = glFunctionLoad[True, "GitCommit"];
		GL`GitCleanupOperationState = glFunctionLoad[True, "GitCleanupOperationState"];
		GL`GitPush = glFunctionLoad[True, "GitPush"];
		GL`GitCherryPick = glFunctionLoad[True, "GitCherryPick"];
		GL`GitMerge = glFunctionLoad[True, "GitMerge"];
		GL`GitMergeBase = glFunctionLoad[True, "GitMergeBase"];
		GL`GitCherryPickCommit = glFunctionLoad[True, "GitCherryPickCommit"];
		GL`GitCreateBranch = glFunctionLoad[True, "GitCreateBranch"];
		GL`GitDeleteBranch = glFunctionLoad[True, "GitDeleteBranch"];
		GL`GitMoveBranch = glFunctionLoad[True, "GitMoveBranch"];
		GL`GitCreateTag = glFunctionLoad[True, "GitCreateTag"];
		GL`GitDeleteTag = glFunctionLoad[True, "GitDeleteTag"];
		GL`GitUpstreamBranch = glFunctionLoad[False, "GitUpstreamBranch"];
		GL`GitSetUpstreamBranch = glFunctionLoad[True, "GitSetUpstreamBranch"];
		GL`GitAddRemote = glFunctionLoad[True, "GitAddRemote"];
		GL`GitDeleteRemote = glFunctionLoad[True, "GitDeleteRemote"];
		GL`GitSetHead = glFunctionLoad[True, "GitSetHead"];
		GL`GitCheckoutHead = glFunctionLoad[True, "GitCheckoutHead"];
		GL`GitCheckoutReference = glFunctionLoad[True, "GitCheckoutReference"];

		GL`GitAddRemovePath = glFunctionLoad[True, "GitAddRemovePath"];
		GL`GitResetRepo = glFunctionLoad[True, "GitResetRepo"];

		GL`GitExpandTree = glFunctionLoad[False, "GitExpandTree"];
		GL`GitWriteTree = glFunctionLoad[False, "GitWriteTree"];
		GL`GitDiffTrees = glFunctionLoad[False, "GitDiffTrees"];
		GL`GitIndexTree = glFunctionLoad[False, "GitIndexTree"];
		GL`GitReadBlob = glFunctionLoad[False, "GitReadBlob"];
		GL`GitWriteBlob = glFunctionLoad[False, "GitWriteBlob"];

		"Initialization complete";
	]
]


(* ::Subsection::Closed:: *)
(*Utilities*)


cleanRepo[repo_GitRepo] :=
	DeleteFile[ FileNames["*.orig", GitProperties[repo, "WorkingDirectory"], Infinity] ]


(* The private key file for SSH authentication. Before $GitCredentialsFile was exported, the variable to set was
   GitLink`Private`$GitCredentialsFile, so that is still honoured. libssh2 doesn't expand "~". *)
credentialsFile[] := ExpandFileName @ Which[
	StringQ[$GitCredentialsFile] && $GitCredentialsFile =!= "",
		$GitCredentialsFile,
	StringQ[GitLink`Private`$GitCredentialsFile] && GitLink`Private`$GitCredentialsFile =!= "",
		GitLink`Private`$GitCredentialsFile,
	True,
		SelectFirst[
			FileNameJoin[{$HomeDirectory, ".ssh", #}]& /@ {"id_ed25519", "id_ecdsa", "id_rsa", "id_dsa"},
			FileExistsQ,
			FileNameJoin[{$HomeDirectory, ".ssh", "id_rsa"}]
		]
]


(* The branch an unborn HEAD names. It is not always master: git_repository_init uses init.defaultBranch. *)
unbornHeadBranch[repo_GitRepo] :=
	Replace[Quiet[ReadString[FileNameJoin[{repo["GitDirectory"], "HEAD"}]]], {
		head_String /; StringStartsQ[head, "ref: refs/heads/"] :> StringTrim[StringDrop[head, StringLength["ref: refs/heads/"]]],
		_ -> "master"}]


isHeadBranch[repo_GitRepo, ref_String] := 
	With[{headBranch = GitProperties[repo, "HeadBranch"]},
		ref === "HEAD" && StringQ[headBranch] && GitBranchQ[repo, headBranch] ||
		ref === headBranch
	]


(* create tmpBranch at result, check it out, move dest, set HEAD to dest, and clean up *)
relocateHeadBranchIfItExists[repo_GitRepo, result_GitObject, throwTag_] :=
	Module[{headBranch = GitProperties[repo, "HeadBranch"]},
		If[GitBranchQ[repo, headBranch] ,
			If[Quiet@GitCheckoutReference[repo, result] === $Failed,
				Message[throwTag::checkoutconflict]; Throw[$Failed, throwTag]];
			GitMoveBranch[headBranch, result];
			GL`GitSetHead[repo["GitDirectory"], headBranch];
		]
	];


(* The library takes the time zone of a signature's "TimeStamp" from the DateObject, and can only use a numeric one.
   A named time zone (e.g. "Asia/Kolkata", or $TimeZone when it is one) is replaced by the offset which it has at
   that instant, so that the time stays the same. Anything else is left for the library to check. *)
numericTimeZone[date:DateObject[dateList_List, granularity_, calendar_, _String | _Entity]] :=
	Replace[
		Quiet[(UnixTime[DateObject[dateList, granularity, calendar, 0]] - UnixTime[date]) / 3600.],
		{offset_Real :> DateObject[dateList, granularity, calendar, offset], _ :> date}];
numericTimeZone[date_] := date;

signatureWithNumericTimeZone[signature_Association /; KeyExistsQ[signature, "TimeStamp"]] :=
	Append[signature, "TimeStamp" -> numericTimeZone[signature["TimeStamp"]]];
signatureWithNumericTimeZone[signature_] := signature;


(*
Utility for stripping lines which start with '#'. Note that this will leave a
blank line as the last line in the result if the last line in the input string
happens to be a comment which does *not* end with a new line.
*)
stripCommentLines[str_String] :=
	StringDelete[str, Shortest[StartOfLine ~~ "#" ~~ ___ ~~ EndOfLine] ~~ {"\n", ""}]


(* ::Subsection::Closed:: *)
(*Introspection*)


$GitLibraryInformation := Join[
<|
	"Location" -> Replace[$GitLibrary, {a_String :> a, _ -> Missing["NotFound"]}],
	"Date" -> Replace[$GitLibrary, {a_String :> FileDate[a], _ -> None}]
|>,
GL`GitLibraryInformation[]]


(* ::Subsection::Closed:: *)
(*Q functions*)


(* A predicate, so it doesn't say why a path isn't a repo it can open (e.g. GitRepoQ::notowner). GitOpen does. *)
GitRepoQ[path_] := With[{abspath = Quiet@AbsoluteFileName[path]}, StringQ[abspath] && TrueQ[Quiet[GL`GitRepoQ[abspath]]]];


GitRemoteQ[repo_GitRepo, remote_] := StringQ[remote] && TrueQ[GL`GitRemoteQ[repo["GitDirectory"], remote]];
GitRemoteQ[__] := $Failed


GitBranchQ[repo_GitRepo, "HEAD"] := GitBranchQ[repo, GitProperties[repo]["HeadBranch"]];
GitBranchQ[repo_GitRepo, branch_] := StringQ[branch] && TrueQ[GL`GitBranchQ[repo["GitDirectory"], branch]];
GitBranchQ[__] := $Failed


GitCommitQ[repo_GitRepo, branch_] := StringQ[branch] && TrueQ[GL`GitCommitQ[repo["GitDirectory"], branch]];
GitCommitQ[GitObject[sha_String, repo_GitRepo]] := TrueQ[GL`GitCommitQ[repo["GitDirectory"], sha]];
GitCommitQ[__] := $Failed


(* ::Subsection::Closed:: *)
(*Query functions*)


$GitPropertiesCacheTTL = 1.0;

CachedGitProperties[gitDir_String] := Replace[GitPropertiesCache[gitDir], {
	{time_, props_} :> props /; (AbsoluteTime[]-time < $GitPropertiesCacheTTL),
	_ :> Last[GitPropertiesCache[gitDir] = {AbsoluteTime[], GL`GitProperties[gitDir]}] }]

FlushRepoPropertiesCache[gitDir_String] := (Quiet[Unset[GitPropertiesCache[gitDir]]]; gitDir)
FlushRepoPropertiesCache[] := Clear[GitPropertiesCache]

Internal`SetValueNoTrack[GitPropertiesCache, True]


GitRepo[assoc_Association]["GitDirectory"] := assoc["GitDirectory"];
GitRepo[assoc_Association]["BareQ"] := assoc["BareQ"];
GitRepo[assoc_Association]["WorkingDirectory"] := assoc["WorkingDirectory"];
GitRepo[assoc_Association][prop_] := GitProperties[GitRepo[assoc], prop];


GitProperties[repo_GitRepo] := CachedGitProperties[repo["GitDirectory"]];

GitProperties[repo_GitRepo, All] := GitProperties[repo];
GitProperties[repo_GitRepo, "Properties"] := Keys[GitProperties[repo]];
GitProperties[repo_GitRepo, "Panel"] := propertiesPanel[repo];
GitProperties[repo_GitRepo, prop: (_String | {___String})] := Lookup[GitProperties[repo], prop];

GitProperties[GitObject[sha_String, repo_GitRepo]?(MatchQ[GitType[#], "Commit"|"Tag"]&)] := GL`GitCommitProperties[repo["GitDirectory"], sha];
GitProperties[GitObject[sha_String, _GitRepo]] := <||>; (* fallthrough for unimplemented properties *)

GitObject[sha_String, repo_GitRepo]["SHA"] := sha;
GitObject[sha_String, repo_GitRepo]["Repo"] := repo;
GitObject[args__][prop_] := GitProperties[GitObject[args], prop];
GitProperties[obj_GitObject, All] := GitProperties[obj];
GitProperties[obj_GitObject, "Properties"] := Keys[GitProperties[obj]];
GitProperties[obj_GitObject, "Panel"] := propertiesPanel[obj];
GitProperties[obj_GitObject, prop: (_String | {___String})] := Lookup[GitProperties[obj], prop];


GitSHA[repo_GitRepo, spec_] := GL`GitSHA[repo["GitDirectory"], spec];
GitSHA[GitObject[sha_, _GitRepo]] := sha;


$GitRangeMemoizations = <||>;
$GitRangeLengthMemoizations = <||>;
(* Only successful results are remembered: a failure (e.g. a commit which hasn't been fetched yet) may not last. *)
memoizeRangeSpec[var_, func_, spec_List] :=
	Module[{sortedSpec = Sort[spec], result},
		result = var[sortedSpec];
		If[MissingQ[result],
			result = func @@ sortedSpec;
			If[ListQ[result] || IntegerQ[result], var[sortedSpec] = result]];
		result
	];
SetAttributes[memoizeRangeSpec, HoldAll];
specToGitObject[repo_GitRepo, ref_String] := ToGitObject[repo, ref];
specToGitObject[repo_GitRepo, Verbatim[Except][ref_String]] := Except[ToGitObject[repo, ref]];
specToGitObject[repo_GitRepo, arg_] := arg;
specToGitObjects[repo_GitRepo, head_, spec_List] :=
	With[{objs = specToGitObject[repo, #]& /@ spec},
		If[FreeQ[objs, $Failed], objs, Message[MessageName[head, "badcommitish"]]; $Failed]];

GitRange[repo_GitRepo, spec: ((_GitObject | Verbatim[Except][_GitObject])..)] := 
	memoizeRangeSpec[$GitRangeMemoizations, GL`GitRange[repo["GitDirectory"], False, ##]&, {spec}];
GitRangeLength[repo_GitRepo, spec: ((_GitObject | Verbatim[Except][_GitObject])..)] :=
	memoizeRangeSpec[$GitRangeLengthMemoizations, GL`GitRange[repo["GitDirectory"], True, ##]&, {spec}];

GitRange[repo_GitRepo, spec: ((_String|_GitObject | Verbatim[Except][_String|_GitObject])..)] :=
	Replace[specToGitObjects[repo, GitRange, {spec}], objs_List :> GitRange[repo, Sequence @@ objs]];
GitRangeLength[repo_GitRepo, spec: ((_String|_GitObject | Verbatim[Except][_String|_GitObject])..)] :=
	Replace[specToGitObjects[repo, GitRangeLength, {spec}], objs_List :> GitRangeLength[repo, Sequence @@ objs]];


GitAheadBehind[repo_GitRepo, local_String, upstream_String] :=
	GL`GitAheadBehind[repo["GitDirectory"], local, upstream];
GitAheadBehind[local_GitObject, remote_GitObject] :=
	GitAheadBehind[local["Repo"], local["SHA"], remote["SHA"]];
GitAheadBehind[local_GitObject, remote_String] :=
	GitAheadBehind[local["Repo"], local["SHA"], remote];
GitAheadBehind[local_String, remote_GitObject] :=
	GitAheadBehind[remote["Repo"], local, remote["SHA"]];
GitAheadBehind[repo_GitRepo, local_GitObject, remote_GitObject] :=
	GitAheadBehind[repo, local["SHA"], remote["SHA"]];
GitAheadBehind[repo_GitRepo, local_String, remote_GitObject] :=
	GitAheadBehind[repo, local, remote["SHA"]];
GitAheadBehind[repo_GitRepo, local_GitObject, remote_String] :=
	GitAheadBehind[repo, local["SHA"], remote];


GitSignature[] := GL`GitSignature[];
GitSignature[repo_GitRepo] := GL`GitSignature[repo["GitDirectory"]];
GitSignature[repo_GitRepo, ref_String] := GL`GitSignature[repo["GitDirectory"], ref];
GitSignature[repo_GitRepo, ref_String, role:("Author" | "Committer")] := GL`GitSignature[repo["GitDirectory"], ref, role];


GitType[GitObject[sha_String, repo_GitRepo]] := GL`GitType[repo["GitDirectory"], sha];
GitType[_] := None;


ToGitObject[repo_GitRepo, ref_String] := GL`ToGitObject[repo["GitDirectory"], ref];
ToGitObject[repo_GitRepo, obj:GitObject[_String, repo_GitRepo]] := obj;
ToGitObject[repo_GitRepo, obj_GitObject] := (Message[ToGitObject::mismatchedgitobj, obj, repo]; obj);
ToGitObject[__] := $Failed;


$GitRepos = {};
GitRepos[] := $GitRepos;
GitRepos[abspath:(_String|_StringExpression)] := Select[$GitRepos,
	StringMatchQ[First[#], abspath,
		IgnoreCase -> ($OperatingSystem === "Windows" || $OperatingSystem === "MacOSX")]&
];


(* ::Subsection::Closed:: *)
(*Visualization*)


nodeLabelFunction[o_GitObject]:=
Labeled[o,
	Placed[
		Tooltip[
			Framed[StringTake[GitSHA[o],8],RoundingRadius->5,Background->RGBColor[0.9,1.,0.9]],
			Dataset[GitProperties[o]]
		], Center]]/;GitType[o]==="Commit";


nodeLabelFunction[o_GitObject]:=
Labeled[o,
	Placed[
		Tooltip[
			Framed[StringTake[GitSHA[o],8],RoundingRadius->5,Background->RGBColor[0.95,0.9,0.95]],
			Dataset[GitExpandTree[o]]
		], Center]]/;GitType[o]==="Tree";


nodeLabelFunction[o_GitObject]:=
Labeled[o,
	Placed[
		Tooltip[
			Framed[StringTake[GitSHA[o],8],RoundingRadius->5,Background->RGBColor[0.95,0.9,0.95]],
			GitReadBlob[o]
		], Center]]/;GitType[o]==="Blob";


computeEdges[commitList_, treeList_, firstLevelList_]:=
Module[{nodeList=Join[commitList,treeList,firstLevelList]},
Cases[Join[
			Flatten[Function[c,{c\[DirectedEdge]#&/@c["Parents"],c\[DirectedEdge]c["Tree"]}]/@commitList],
			If[firstLevelList==={},{},Flatten[Function[t,{t\[DirectedEdge]#&/@(GitExpandTree[t][[All,"Object"]])}]/@treeList]]
		],Alternatives@@nodeList\[DirectedEdge]Alternatives@@nodeList]];


Options[GitGraph] = {"GraphDetail"->"Commits"};

GitGraph[r:(_String|_GitRepo), opts:OptionsPattern[]] := GitGraph[r, "HEAD", opts];
GitGraph[r_String, ref_, opts:OptionsPattern[]] := GitGraph[GitOpen[r], ref, opts];
GitGraph[r_GitRepo, ref_, opts:OptionsPattern[]] := GitGraph[GitRange[r, ref], opts];
GitGraph[commitList:{___GitObject}, opts:OptionsPattern[]] :=
Module[{nodeList, treeList, firstLevelList, objs},
	objs = OptionValue["GraphDetail"];
	treeList=If[StringMatchQ[objs, "Trees"|"Blobs"], #["Tree"]&/@commitList, {}];
	firstLevelList=If[objs==="Blobs", Union[Flatten[GitExpandTree/@treeList][[All, "Object"]]], {}];
	nodeList=nodeLabelFunction/@Join[commitList, treeList, firstLevelList];
	Graph[nodeList, computeEdges[commitList, treeList, firstLevelList],
		GraphLayout->{"GridEmbedding", "Dimension"->{3,3}},
		EdgeShapeFunction->{{"FilledArrow", "ArrowSize"->0.05}},
		BaseStyle->{TooltipBoxOptions->{LabelStyle->
			{Magnification->Dynamic@AbsoluteCurrentValue[EvaluationNotebook[], Magnification]}}}
	]]


(* ::Subsection::Closed:: *)
(*Git commands*)


(* ::Subsubsection::Closed:: *)
(*Repo management*)


(* GitRepos[path] would treat the characters * and @ in the path as wildcards. *)
samePathQ[path1_String, path2_String] :=
	If[MemberQ[{"Windows", "MacOSX"}, $OperatingSystem], ToLowerCase[path1] === ToLowerCase[path2], path1 === path2];

GitOpen[path_String]:=
	Module[{abspath = AbsoluteFileName[path], repos, repo},
		repos = If[StringQ[abspath], Select[$GitRepos, samePathQ[First[#], abspath]&], {}];
		Which[
			MatchQ[repos, {(_ -> _GitRepo)..}], repos[[1,2]],
			!StringQ[abspath], $Failed,
			(* The library says why it can't open a repo (e.g. GitOpen::notowner), but a path which isn't a repo
			   just gives $Failed. *)
			True,
				repo = Quiet[GL`GitOpen[abspath], GitOpen::badrepo];
				If[MatchQ[repo, _GitRepo], PrependTo[$GitRepos, abspath -> repo], repo = $Failed];
				repo]
	];


(* FIXME: Implement *)
GitClose[repo_GitRepo] := (
	GL`GitClose[repo["GitDirectory"]];
	$GitRepos = Select[$GitRepos, Last[#]["GitDirectory"] =!= repo["GitDirectory"]&];
	(* The memoized ranges hold GitObjects, and so their repos. *)
	$GitRangeMemoizations = <||>;
	$GitRangeLengthMemoizations = <||>;
)


(* ::Subsubsection::Closed:: *)
(*Repo creation*)


Options[GitClone] = {"Bare" -> False, "ProgressMonitor" -> None};

(* URIs which libgit2 resolves itself, rather than local paths. These include scp-like SSH addresses,
   [user@]host:path; a one-letter host would be a Windows drive letter. *)
remoteURIQ[uri_String] :=
	MatchQ[URLParse[uri, "Scheme"], "http" | "https" | "ssh" | "git" | "file" | "git+ssh" | "ssh+git"] ||
	!FileExistsQ[uri] && StringMatchQ[uri, RegularExpression["([^/\\\\@:]+@)?[^/\\\\:]{2,}:.+"]];

GitClone[uri_String, opts:OptionsPattern[]] :=
	Module[{dirName = Last[StringSplit[uri, "/"|"\\"|":"]]},
		dirName = StringReplace[dirName, c__~~".git"~~EndOfString :> c];
		GitClone[uri, FileNameJoin[{Directory[], dirName}], opts]
	];
GitClone[uri_String, localPath_String, OptionsPattern[]] :=
	Catch[Module[{result, source = uri, dir = ExpandFileName[localPath], dirExistedQ, initrepo},
		If[!remoteURIQ[uri] && !StringQ[source = AbsoluteFileName[uri]],
			Message[GitClone::nosrcdir, uri]; Throw[$Failed, GitClone]];
		dirExistedQ = DirectoryQ[dir];
		(* GL`GitClone doesn't create the directories with the
			right permissions.  GitInit does.  So init, then clean it out. *)
		If[GitRepoQ[dir],
			Message[GitClone::repoexists]; Throw[$Failed, GitClone]];
		initrepo = GitInit[dir];
		If[!MatchQ[initrepo, _GitRepo],
			Message[GitClone::nocreate, dir]; Throw[$Failed, GitClone]];
		(* Close the repo first, so that neither GitOpen nor the library keeps it after it's deleted. *)
		GitClose[initrepo];
		DeleteDirectory[FileNameJoin[{dir, ".git"}],DeleteContents->True];
		result = GL`GitClone[source, dir, credentialsFile[],
			TrueQ @ OptionValue["Bare"],
			OptionValue["ProgressMonitor"]
		];
		If[MatchQ[result, _GitRepo], PrependTo[$GitRepos, AbsoluteFileName[dir] -> result]];
		(* If the clone failed and the directory didn't exist before, delete it. *)
		If[result === $Failed && Not[dirExistedQ] && DirectoryQ[dir],
			DeleteDirectory[dir, DeleteContents -> True]
		];
		result
	], GitClone]


Options[GitInit] = {"Bare" -> False, "Description" -> None, "Overwrite" -> False, "WorkingDirectory" -> None};

GitInit[path_String, opts:OptionsPattern[]] := Catch[Module[{result, directory = ExpandFileName[path]},
	(* ExpandFileName gives $Failed, with a message, for ~name when there is no user name, which the library would take
	   as the directory name "$Failed". *)
	If[!StringQ[directory], Throw[$Failed, GitInit]];
	If[GitRepoQ[path],
		If[!TrueQ[OptionValue["Overwrite"]],
			Message[GitInit::repoexists]; Throw[$Failed, GitInit]];
		(* Release the repo which is about to be reinitialized. *)
		Quiet[GitClose[GitOpen[path]]]];
	result = GL`GitInit[directory, OptionValue["WorkingDirectory"],
		OptionValue["Bare"], OptionValue["Description"], OptionValue["Overwrite"]];
	If[MatchQ[result, _GitRepo], PrependTo[$GitRepos, AbsoluteFileName[path] -> result]];
	result],
GitInit]


(* ::Subsubsection::Closed:: *)
(*Commit creation*)


Options[GitCommit] = {
	"AuthorSignature"->Automatic,
	"CommitterSignature"->Automatic,
	"StripCommentLines"->True};

GitCommit[repo_GitRepo, log_String, opts:OptionsPattern[]] :=
	GitCommit[repo, log, Automatic, opts];
GitCommit[repo_GitRepo, log_String, tree_, None, opts:OptionsPattern[]] :=
	GitCommit[repo, log, tree, {}, opts];

GitCommit[repo_GitRepo, log_String, tree_, parents_List, opts:OptionsPattern[]] :=
	Catch[Module[
		{resolvedTree = tree,
		indexTree = GL`GitIndexTree[repo],
		resolvedParents = ToGitObject[repo, #]& /@ parents,
		commitMessage, headUpdate, result},

		(* figure out the tree to be committed *)
		If[resolvedTree === Automatic, resolvedTree = indexTree];
		If[GitType[resolvedTree] =!= "Tree",
			Message[GitCommit::notree]; Throw[$Failed, GitCommit]];
		If[!AllTrue[resolvedParents, GitCommitQ],
			Message[GitCommit::badcommitish]; Throw[$Failed, GitCommit]];
		
		commitMessage = If[TrueQ[OptionValue["StripCommentLines"]], stripCommentLines[log], log];

		(* Resolve what to do about HEAD before the commit is created (which changes no refs), as only a commit which
		   is to go on HEAD concludes a merge in progress, and gets the merged heads as parents. A test which is
		   neither True nor False (isHeadBranch of a GitObject) leaves HEAD and the branches alone. The properties are
		   read afresh, as they were after the commit. *)
		FlushRepoPropertiesCache[repo["GitDirectory"]];
		headUpdate = Replace[
			Which[
				TrueQ[GitProperties[repo, "BareQ"]],
					None,
				(* the first commit on a new branch *)
				TrueQ[repo["EmptyQ"]] || TrueQ[repo["UnbornHeadQ"]] && parents === {},
					"CreateHeadBranch",
				parents === {},
					None,
				indexTree === resolvedTree && isHeadBranch[repo, parents[[1]]],
					"MoveHeadBranch",
				(* HEAD's commit, as "HEAD" when HEAD is detached, as a SHA or as another reference, but not as a local
				   branch, which is moved as with any other tree (it didn't move, and HEAD was detached onto the commit) *)
				indexTree === resolvedTree && ToGitObject[repo, parents[[1]]] === ToGitObject[repo, "HEAD"] &&
						!TrueQ[GitBranchQ[repo, parents[[1]]]],
					"SetHead",
				isHeadBranch[repo, parents[[1]]],
					"RelocateHeadBranch",
				parents[[1]] === "HEAD", (* detached *)
					"CheckoutHead",
				GitBranchQ[repo, parents[[1]]],
					"MoveBranch",
				True,
					None
			],
			Except[_String] -> None];

		(* create the commit *)
		result = GL`GitCommit[repo["GitDirectory"], commitMessage, resolvedTree, resolvedParents,
			signatureWithNumericTimeZone[OptionValue["AuthorSignature"]],
			signatureWithNumericTimeZone[OptionValue["CommitterSignature"]],
			MemberQ[{"MoveHeadBranch", "SetHead", "RelocateHeadBranch", "CheckoutHead"}, headUpdate]];

		(* A commit which goes on HEAD ends the merge, cherry-pick or revert in progress (or the files that
		   git merge --squash leaves), as git commit does, but only once HEAD is on it: when HEAD moves to it, the
		   library does that, and when HEAD's branch moves to it, this does. *)
		If[TrueQ[GitCommitQ[result]],
			Switch[headUpdate,
				"CreateHeadBranch",
					GitCreateBranch[repo, unbornHeadBranch[repo], result],
				"MoveHeadBranch",
					If[TrueQ[GitMoveBranch[repo["HeadBranch"], result]],
						GL`GitCleanupOperationState[repo["GitDirectory"]]],
				"SetHead",
					GL`GitSetHead[repo["GitDirectory"], GitSHA[result]],
				"RelocateHeadBranch",
					relocateHeadBranchIfItExists[repo, result, GitCommit],
				"CheckoutHead",
					GitCheckoutReference[repo, result],
				"MoveBranch",
					GitMoveBranch[parents[[1]], result],
				None,
					Null
			]];
		result
	], GitCommit];

GitCommit[repo_GitRepo, log_String, tree_, opts:OptionsPattern[]] :=
	GitCommit[repo, log, tree, If[ToGitObject[repo, "HEAD"]===$Failed, {}, {"HEAD"}], opts];
GitCommit[repo_GitRepo, log_String, tree_, parent_, opts:OptionsPattern[]] :=
	GitCommit[repo, log, tree, {parent}, opts];

Options[GitCherryPick] = {};

(* flaky...returns true false with a changed index...decide what to do here *)
GitCherryPick[repo_GitRepo, commit:(_String|_GitObject), branch_String, OptionsPattern[]] :=
	GL`GitCherryPick[repo["GitDirectory"], commit];

(* much better...returns the SHA of the new commit or $Failed *)
GitCherryPick[repo_GitRepo, fromCommit:(_String|_GitObject), toCommit:(_String|_GitObject), reference_String] :=
	GL`GitCherryPickCommit[repo["GitDirectory"], fromCommit, toCommit, reference];
GitCherryPick[___] := $Failed;


Options[GitMerge] = {
	"CommitMessage"->None,
	"ConflictFunctions"-><||>,
	"FinalFunctions"-><||>,
	"ProgressMonitor"->None,
	"AllowCommit"->True,
	"AllowFastForward"->True,
	"AllowIndexChanges"->True,
	"MergeStrategy"->{},
	"StripCommentLines"->True};

GitMerge[repo_GitRepo, source_List, dest:(None|_String):"HEAD", OptionsPattern[]] :=
	Catch[Module[{result, oldCommit,realDest, commitMessage},
		realDest = If[dest === "HEAD" && KeyExistsQ[GitProperties[repo], "HeadBranch"],
						GitProperties[repo, "HeadBranch"],
						dest];
		If[realDest =!= None && !GitBranchQ[repo, realDest],
			Message[GitMerge::nobranch, realDest]; Throw[$Failed, GitMerge]];
		
		commitMessage = OptionValue["CommitMessage"];
		If[StringQ[commitMessage] && OptionValue["StripCommentLines"],
			commitMessage = stripCommentLines[commitMessage]];
		
		(* Create commit *)
		If[realDest =!= None, oldCommit = ToGitObject[repo, realDest]];
		result = GL`GitMerge[repo["GitDirectory"], source, realDest,
			commitMessage,
			{OptionValue["ConflictFunctions"], OptionValue["FinalFunctions"], OptionValue["ProgressMonitor"]},
			OptionValue["AllowCommit"],
			OptionValue["AllowFastForward"],
			OptionValue["AllowIndexChanges"],
			OptionValue["MergeStrategy"]
		];

		(* Branch management: the library doesn't move realDest. If it's the HEAD branch, check out the result, *)
		(* move realDest, and set HEAD to realDest. Otherwise, move realDest to the merge (or fast-forward) *)
		(* commit, which descends from it, and leave the index and working tree alone. *)
		If[MatchQ[result, _GitObject] && realDest =!= None,
			If[realDest === GitProperties[repo, "HeadBranch"],
				relocateHeadBranchIfItExists[repo, result, GitMerge],
				If[GitMergeBase[repo, oldCommit, result] === oldCommit, GitMoveBranch[realDest, result]]]];

		result],
	GitMerge];

GitMerge[repo_GitRepo, source:(_String|_GitObject), dest:(None|_String):"HEAD", opts:OptionsPattern[]] :=
	GitMerge[repo, {source}, dest, opts];


(* ::Subsubsection::Closed:: *)
(*Remote communication*)


Options[GitFetch] = {"Prune" -> Automatic, "DownloadTags" -> Automatic};

GitFetch[repo_GitRepo, remote_String, OptionsPattern[]] :=
	GL`GitFetch[repo["GitDirectory"], remote, credentialsFile[], OptionValue["Prune"], OptionValue["DownloadTags"]];


Options[GitPull] = Union[Options[GitMerge], Options[GitFetch]];

GitPull[repo_GitRepo, remote:(_String|None), commit_GitObject, opts:OptionsPattern[]] :=
	Catch[
		If[remote =!= None && !GitRemoteQ[repo, remote],
			Message[GitPull::badremote]; Throw[$Failed, GitPull]];
		If[!GitCommitQ[commit],
			Message[GitPull::badcommit, commit]; Throw[$Failed, GitPull]];
		If[TrueQ[GitProperties[repo, "DetachedHeadQ"]],
			Message[GitPull::detachedhead]; Throw[$Failed, GitPull]];

		If[remote =!= None,
			GitFetch[repo, remote, Sequence @@ FilterRules[Flatten[{opts}], Options[GitFetch]]]];
		GitMerge[repo, commit, Sequence @@ FilterRules[Flatten[{opts}], Options[GitMerge]]],
	GitPull];

GitPull[repo_GitRepo, remote:(_String|None), branch_String, opts:OptionsPattern[]] :=
	Module[{commit = $Failed, remoteArg = remote},
		If[StringQ[remote] && GitRemoteQ[repo, remote],
			GitFetch[repo, remote, Sequence @@ FilterRules[Flatten[{opts}], Options[GitFetch]]];
			commit = ToGitObject[repo, remote <> "/" <> branch];
			remoteArg = None; (* prevent a double-fetch *)
		];
		If[commit === $Failed, commit = ToGitObject[repo, branch]];
		GitPull[repo, remoteArg, commit, opts]
	];

GitPull[repo_GitRepo, remote:(_String|None), opts:OptionsPattern[]] :=
	Module[{upstreamBranch, realRemote = remote},
		upstreamBranch = Quiet@GitUpstreamBranch[repo, GitProperties[repo, "HeadBranch"]];
		If[StringQ[upstreamBranch],

			(* An upstream branch in a remote is named remote/branch; a local one isn't fetched. *)
			If[realRemote === None,
				realRemote = First[StringSplit[upstreamBranch, "/"]];
				If[!GitRemoteQ[repo, realRemote], realRemote = None]];
			If[realRemote =!= None,
				GitFetch[repo, realRemote, Sequence @@ FilterRules[Flatten[{opts}], Options[GitFetch]]]];
			GitPull[repo, None, ToGitObject[repo, upstreamBranch], opts],

			Message[GitPull::noupstream, GitProperties[repo, "HeadBranch"]]; $Failed]
	];

GitPull[repo_GitRepo, opts:OptionsPattern[]] := GitPull[repo, None, opts];


Options[GitPush] = {};

GitPush[repo_GitRepo, remote_String, branch_String, OptionsPattern[]] :=
	GL`GitPush[repo["GitDirectory"], remote, credentialsFile[], branch];


(* ::Subsubsection::Closed:: *)
(*Index management*)


(* Paths (and path specs) are relative to the working directory of the repo. Make an absolute path in the working
   directory relative to it, and leave any other path alone. libgit2 gives the working directory with symbolic links
   resolved (e.g. /private/tmp/repo for /tmp/repo on macOS), so if the path isn't in it as given, compare the paths
   with symbolic links resolved too: those in its directory, and then, for a directory, all of them (a symbolic link
   to the working directory). An absolute path outside the working directory can't match anything, which head
   (GitAdd or GitReset) says. A path which can't be expanded is left alone too, so that the library always gets a
   string. On Windows, libgit2 gives the working directory in long form, so a path with 8.3 short names (see
   windowsLongPath), absolute or relative, is compared in long form. *)
repoRelativePath[repo_GitRepo, path_String, head_Symbol] :=
	Module[{workingDirectory = repo["WorkingDirectory"], target = path, long, expanded, resolvedWorkingDirectory,
			relative},
		If[!StringQ[workingDirectory], Return[path]];
		(* An absolute path which isn't in the working directory even in long form is resolved below in long form. *)
		If[TrueQ[$shortPathNamesQ],
			long = windowsLongPath[path, workingDirectory];
			If[StringQ[long],
				relative = windowsPathRelativeToDirectory[long, workingDirectory];
				If[StringQ[relative], Return[relative]];
				target = long]];
		If[!absolutePathQ[path], Return[path]];
		expanded = Quiet[ExpandFileName[target]];
		If[!StringQ[expanded], Return[path]];
		relative = pathRelativeToDirectory[expanded, ExpandFileName[workingDirectory]];
		If[relative === None,
			resolvedWorkingDirectory = Replace[Quiet[AbsoluteFileName[workingDirectory]],
				Except[_String] :> ExpandFileName[workingDirectory]];
			relative = pathRelativeToDirectory[resolveDirectoryLinks[target], resolvedWorkingDirectory];
			If[relative === None && DirectoryQ[target],
				relative = Replace[Quiet[AbsoluteFileName[target]], {
					resolved_String :> pathRelativeToDirectory[resolved, resolvedWorkingDirectory],
					_ -> None}]]];
		If[relative === None,
			Message[head::outsiderepo, path, workingDirectory]; path,
			relative]
	];

(* "*" for the directory itself, the path relative to the directory if it is in it, and otherwise None. *)
pathRelativeToDirectory[path_String, directory_String] :=
	With[{prefix = StringTrim[directory, $PathnameSeparator | "/" ~~ EndOfString] <> $PathnameSeparator,
			trimmed = StringTrim[path, ($PathnameSeparator | "/") .. ~~ EndOfString] <> $PathnameSeparator,
			ignoreCase = $OperatingSystem =!= "Unix"},
		Which[
			StringLength[trimmed] == StringLength[prefix] && StringStartsQ[trimmed, prefix, IgnoreCase -> ignoreCase], "*",
			StringStartsQ[path, prefix, IgnoreCase -> ignoreCase], StringDrop[path, StringLength[prefix]],
			True, None
		]
	];

(* The path with the symbolic links in its directory resolved, but not one in its last component, which may be a
   symbolic link in the repo. Only the part of the directory which exists can be resolved (a deleted file's directory
   may be deleted too). AbsoluteFileName would issue a message for a path which doesn't exist. *)
resolveDirectoryLinks[path_String] :=
	Module[{expanded = ExpandFileName[path], directory, rest = {}, resolved},
		directory = DirectoryName[expanded];
		While[directory =!= "" && !DirectoryQ[directory],
			PrependTo[rest, FileNameTake[directory]];
			directory = DirectoryName[directory]];
		resolved = If[directory === "", $Failed, Quiet[AbsoluteFileName[directory]]];
		If[StringQ[resolved], FileNameJoin[Join[{resolved}, rest, {FileNameTake[expanded]}]], expanded]
	];

(* Only "~" by itself or before a separator is the home directory. git never expands "~name", so a path such as
   "~$report.docx" (the lock file of an open Office document) is a file in the repo, like other relative paths. *)
absolutePathQ[path_String] :=
	StringMatchQ[path, ("/" | ("~" ~~ ("/" | "\\" | EndOfString)) | "\\\\" | (LetterCharacter ~~ ":" ~~ ("\\" | "/"))) ~~ ___];

(* On Windows, a path can name a directory or file by its 8.3 short name, such as RUNNER~1 for runneradmin (which
   %TEMP% often has) or PROGRA~1 for Program Files. libgit2 gives the working directory in
   long form, so a path with short names is compared with it in long form, which the library makes (GitLongPathName
   gives back the path itself if it can't, and off Windows). The code below handles Windows paths as strings, whatever
   the platform, so that the tests can check it anywhere, with $shortPathNamesQ set and a mock longPathName. Off
   Windows, it isn't used. *)
$shortPathNamesQ = $OperatingSystem === "Windows";

longPathName[path_String] := Replace[Quiet[GL`GitLongPathName[path]], Except[_String] -> path];

(* The absolute path, with its short names expanded, of a path (a relative one being relative to the working
   directory), or None if it has none, or isn't a Windows path. *)
windowsLongPath[path_String, workingDirectory_String] :=
	Module[{absolute = windowsAbsolutePath[path, workingDirectory], long},
		If[!StringQ[absolute], Return[None]];
		long = longPathName[absolute];
		If[StringQ[long] && ToLowerCase[long] =!= ToLowerCase[absolute], long, None]
	];

(* The absolute form of a Windows path, a relative one being relative to the directory, with backslashes and without
   "." and ".." components or repeated separators, or None if it has no drive or share. *)
windowsAbsolutePath[path_String, directory_String] :=
	Module[{full, root, components},
		full = StringReplace[
			Which[
				StringMatchQ[path, "~" ~~ ("/" | "\\" | EndOfString) ~~ ___], $HomeDirectory <> StringDrop[path, 1],
				absolutePathQ[path], path,
				True, directory <> "\\" <> path],
			"/" -> "\\"];
		root = First[StringCases[full,
			StartOfString ~~ r:((LetterCharacter ~~ ":") | ("\\\\" ~~ Except["\\"].. ~~ "\\" ~~ Except["\\"]..)) ~~
				("\\" | EndOfString) :> r, 1], None];
		If[root === None, Return[None]];
		components = Fold[
			Switch[#2, "" | ".", #1, "..", Drop[#1, -Min[1, Length[#1]]], _, Append[#1, #2]]&,
			{}, StringSplit[StringDrop[full, StringLength[root]], "\\", All]];
		StringJoin[root, "\\", StringRiffle[components, "\\"],
			If[components =!= {} && StringEndsQ[full, "\\"], "\\", ""]]
	];

(* As pathRelativeToDirectory, for Windows paths: "*" for the directory itself, the path relative to the directory if
   it is in it, and otherwise None. *)
windowsPathRelativeToDirectory[path_String, directory_String] :=
	Module[{prefix = windowsAbsolutePath[directory, directory], trimmed},
		If[!StringQ[prefix], Return[None]];
		prefix = StringTrim[prefix, "\\" ~~ EndOfString] <> "\\";
		trimmed = StringTrim[path, "\\" ~~ EndOfString] <> "\\";
		Which[
			ToLowerCase[trimmed] === ToLowerCase[prefix], "*",
			StringStartsQ[path, prefix, IgnoreCase -> True], StringDrop[path, StringLength[prefix]],
			True, None
		]
	];


Options[GitAdd] = {"Force"->False};

(* returns True/False, sets the branch on the given commit *)
GitAdd[repo_GitRepo, path_String, OptionsPattern[]] :=
	GL`GitAddRemovePath[repo["GitDirectory"], repoRelativePath[repo, path, GitAdd], "GitAdd", OptionValue["Force"]];
GitAdd[repo_GitRepo, All, opts:OptionsPattern[]] := GitAdd[repo, "*", opts]
GitAdd[repo_GitRepo, paths:{___String}, opts:OptionsPattern[]] :=
	Flatten[GitAdd[repo, #, opts]& /@ paths]


Options[GitReset] = {};

(* returns True/False, sets the branch on the given commit *)
GitReset[repo_GitRepo, path_String, OptionsPattern[]] :=
	GL`GitAddRemovePath[repo["GitDirectory"], repoRelativePath[repo, path, GitReset], "GitReset", False];
GitReset[repo_GitRepo, All, opts:OptionsPattern[]] := GitReset[repo, "*", opts]
GitReset[repo_GitRepo, paths:{___String}, opts:OptionsPattern[]] :=
	Flatten[GitReset[repo, #, opts]& /@ paths]


(* git reset --soft, --mixed or --hard, without paths. The mode's name is in any case, as in "HARD". *)
GitResetRepo[repo_GitRepo, ref:(_String|_GitObject), mode_:"Mixed"] :=
	With[{modeName = If[StringQ[mode], SelectFirst[{"Soft", "Mixed", "Hard"}, ToLowerCase[#] === ToLowerCase[mode]&], None]},
		If[StringQ[modeName],
			GL`GitResetRepo[repo["GitDirectory"], Replace[ref, obj_GitObject :> GitSHA[obj]], modeName],
			(* in InputForm, so that "", " hard" and the symbol Hard can be told apart from "Hard" *)
			Message[GitResetRepo::badmode, InputForm[mode]]; $Failed]
	];
GitResetRepo[___] := (Message[GitResetRepo::invalidarguments]; $Failed)


(* ::Subsubsection::Closed:: *)
(*Branch management*)


Options[GitCreateBranch] = {"Checkout"->False, "Force"->False, "UpstreamBranch"->None};

(* returns True/False, sets the branch on the given commit *)
GitCreateBranch[repo_GitRepo, branch_String, commit:(_String|_GitObject):"HEAD", OptionsPattern[]] :=
	Module[{result = GL`GitCreateBranch[repo["GitDirectory"], branch, commit, TrueQ[OptionValue["Force"]]],
			remoteBranches = repo["RemoteBranches"]},
		Which[
			!result,
				Null,
			MemberQ[remoteBranches, OptionValue["UpstreamBranch"]],
				GitSetUpstreamBranch[repo, branch, OptionValue["UpstreamBranch"]],
			OptionValue["UpstreamBranch"] === Automatic && MemberQ[remoteBranches, commit],
				GitSetUpstreamBranch[repo, branch, commit],
			True,
				Null
		];
		If[result && TrueQ[OptionValue["Checkout"]], GitCheckoutReference[repo, branch]];
		result
	];


Options[GitDeleteBranch] = {"Force"->False, "RemoteBranch"->False};

(* returns Null/$Failed, deletes the given branch *)
GitDeleteBranch[repo_GitRepo, branch_String, OptionsPattern[]] :=
	GL`GitDeleteBranch[repo["GitDirectory"], branch, TrueQ[OptionValue["Force"]], TrueQ[OptionValue["RemoteBranch"]]];


Options[GitMoveBranch] = {};

(* returns True/False, sets the branch on the given commit *)
GitMoveBranch["HEAD", obj:GitObject[_String, repo_GitRepo], source_:None, opts:OptionsPattern[]] :=
	GitMoveBranch[GitProperties[repo]["HeadBranch"], obj, source, opts];
GitMoveBranch[branch_String, GitObject[dest_String, repo_GitRepo], source_:None, OptionsPattern[]] :=
	GL`GitMoveBranch[
		repo["GitDirectory"],
		StringReplace[branch, StartOfString~~"refs/heads/"~~val__:>val],
		dest, source
	];


Options[GitUpstreamBranch] = {};

(* returns the upstream branch for the given branch, or None if there is none, or $Failed *)
GitUpstreamBranch[repo_GitRepo, branch_String, OptionsPattern[]] :=
	GL`GitUpstreamBranch[repo["GitDirectory"], branch];


Options[GitSetUpstreamBranch] = {"Force"->False};

(* returns True/False, sets the branch on the given commit *)
GitSetUpstreamBranch[repo_GitRepo, branch_String, upstreamBranch_String, OptionsPattern[]] :=
	If[TrueQ[OptionValue["Force"]] || Quiet[MatchQ[GitUpstreamBranch[repo, branch], None|upstreamBranch]],
		GL`GitSetUpstreamBranch[repo["GitDirectory"], branch, upstreamBranch],
		False];


Options[GitCreateTrackingBranch] = {};

GitCreateTrackingBranch[repo_GitRepo, refName_String, remoteRef_String:"", OptionsPattern[]] :=
	Catch[Module[{remote,upstreamRef = remoteRef},
		If[upstreamRef==="",
			remote = "origin"; (* fix me *)
			upstreamRef = remote<>"/"<>refName;
			If[FreeQ[GitProperties[repo]["RemoteBranches"], upstreamRef],
				Message[GitCreateTrackingBranch::noremotebranch, upstreamRef];
				Throw[$Failed, "GitCreateTrackingBranch"]
			];
		];
		GitCreateBranch[repo, refName, upstreamRef];
		GitSetUpstreamBranch[repo, refName, upstreamRef];
		(* hmm...what should this return? *)
	], "GitCreateTrackingBranch"]


(* ::Subsubsection::Closed:: *)
(*Tag management*)


Options[GitCreateTag] = {"Force"->False, "Signature"->Automatic};

(* returns True/False *)
GitCreateTag[repo_GitRepo, tag_String, commit:(_String|_GitObject):"HEAD", message:(None|_String):None, OptionsPattern[]] :=
	GL`GitCreateTag[repo["GitDirectory"], tag, commit, message, TrueQ[OptionValue["Force"]],
		signatureWithNumericTimeZone[OptionValue["Signature"]]];


Options[GitDeleteTag] = {};

(* returns Null/$Failed, deletes the given tag(s) *)
GitDeleteTag[repo_GitRepo, tag_String, OptionsPattern[]] := GL`GitDeleteTag[repo["GitDirectory"], tag];
GitDeleteTag[repo_GitRepo, tags:{___String}] := GitDeleteTag[repo, #]& /@ tags /. {{Null...}->Null, _->$Failed};


(* ::Subsubsection::Closed:: *)
(*Remote management*)


Options[GitAddRemote] = {};

GitAddRemote[repo_GitRepo, remote_String, uri_String] :=
	GL`GitAddRemote[repo["GitDirectory"], remote, uri];


Options[GitDeleteRemote] = {};

GitDeleteRemote[repo_GitRepo, remote_String, OptionsPattern[]] :=
	GL`GitDeleteRemote[repo["GitDirectory"], remote];


(* ::Subsubsection::Closed:: *)
(*Working directory*)


Options[GitStatus] = {"DetectRenames" -> False, "IncludeIgnored" -> False, "RecurseUntrackedDirectories" -> False};

GitStatus[repo_GitRepo, opts:OptionsPattern[]] := GL`GitStatus[repo["GitDirectory"], OptionValue["DetectRenames"], OptionValue["IncludeIgnored"], OptionValue["RecurseUntrackedDirectories"]];

GitStatus[repo_GitRepo, All, opts:OptionsPattern[]] := GitStatus[repo, opts];
GitStatus[repo_GitRepo, "Properties", opts:OptionsPattern[]] := Replace[GitStatus[repo, opts], status_Association :> Keys[status]];
GitStatus[repo_GitRepo, prop: (_String | {___String}), opts:OptionsPattern[]] := Replace[GitStatus[repo, opts], status_Association :> Lookup[status, prop]];


(* FIXME...this is old code that needs to be updated for current documentation *)
Options[GitCheckoutFiles] = {"CheckoutStrategy"->{"Safe"}, "Notifications"-><||>};

GitCheckoutFiles[repo_GitRepo, refName_String, OptionsPattern[]] :=
	Module[{result},
		If[!GitCommitQ[repo, refName] && GitCreateTrackingBranch[repo, refName]===$Failed,

			Message[GitCheckoutFiles::refNotFound, refName]; $Failed,
			result = If[refName === "HEAD", ToGitObject[repo, refName], GL`GitSetHead[repo["GitDirectory"], refName]];

			If[result =!= $Failed, GL`GitCheckoutHead[repo["GitDirectory"], OptionValue["CheckoutStrategy"], OptionValue["Notifications"]]];
			result
		]
	]


Options[GitCheckoutReference] = {
	"Create" -> False,
	"Force" -> False,
	"UpstreamBranch" -> Automatic,
	"UpstreamRemote" -> Automatic
};

GitCheckoutReference[repo_GitRepo, refName_String, OptionsPattern[]] :=
Module[{props = GitProperties[repo], localBranches, remoteBranches, remotes},
	localBranches = props["LocalBranches"];
	remoteBranches = Replace[OptionValue["UpstreamBranch"], {s_String :> {s}, _ :> props["RemoteBranches"]}];
	remotes = Replace[OptionValue["UpstreamRemote"], {s_String :> {s}, _ :> Keys[props["Remotes"]]}];

	(* A ref which isn't a local branch may be a remote branch to track, but HEAD is not: it would match the symbolic
	   ref origin/HEAD, which clones have. *)
	If[refName =!= "HEAD" && !MemberQ[localBranches, refName],
		remoteBranches = Cases[remoteBranches, Alternatives @@ (# <> "/" <> refName &)/@ remotes];
		If[MatchQ[remoteBranches, {__String}],
			GitCreateBranch[repo, refName, First[remoteBranches], "UpstreamBranch" -> Automatic]
		]
	];
	Which[
		TrueQ @ OptionValue["Create"] && TrueQ @ GitCreateBranch[repo, refName, "Force" -> OptionValue["Force"], "Checkout" -> True],
			ToGitObject[repo, "HEAD"],
		TrueQ @ OptionValue["Create"],
			$Failed, (* FIXME...inconsistent return vals don't seem right *)
		ToGitObject[repo, refName] === $Failed,
			Missing["NoReference"],
		TrueQ[OptionValue["Force"]],
			GitCheckoutFiles[repo, refName, "CheckoutStrategy"->{"Force"}],
		True,
			GL`GitCheckoutReference[repo["GitDirectory"], refName]
	]
];

GitCheckoutReference[repo_GitRepo, commit_GitObject, opts:OptionsPattern[]] :=
	GitCheckoutReference[repo, GitSHA[commit], opts];


(* ::Subsubsection::Closed:: *)
(*Queries*)


Options[GitMergeBase] = {};

GitMergeBase[repo_GitRepo, commits__, OptionsPattern[]] :=
	GL`GitMergeBase[repo["GitDirectory"], commits];
GitMergeBase[commits:GitObject[_, repo_GitRepo].., OptionsPattern[]] :=
	GL`GitMergeBase[repo["GitDirectory"], commits];


(* ::Subsection::Closed:: *)
(*Bare metal Git operations*)


Options[GitExpandTree] = {};

(* returns a list of GitObjects *)
GitExpandTree[obj_GitObject, depth_:1] := 
	Switch[GitType[obj],
		"Commit"|"Tag", GL`GitExpandTree[GitProperties[obj]["Tree"], depth],
		"Tree", GL`GitExpandTree[obj, depth],
		_, obj];
GitExpandTree[objs:{___GitObject}, depth_:1] :=
	Map[GitExpandTree[#, depth]&, objs]


Options[GitWriteTree] = {};

(* returns a list of GitObjects *)
GitWriteTree[objs:{__Association}] := GL`GitWriteTree[objs]
GitWriteTree[objs_Dataset] := GitWriteTree[Normal[objs]]


(* returns files which are different between the two trees *)
(* some files may only exist in one of the trees *)
gitDiffTrees[tree1_GitObject, tree2_GitObject] :=
	GL`GitDiffTrees[tree1, tree2];


Options[GitReadBlob] = {CharacterEncoding->"UTF8", "PathNameHint"->None};

(* returns a list of GitObjects *)
GitReadBlob[blob_GitObject, format_:"String", o:OptionsPattern[]] :=
Catch[Module[{encoding=Quiet@OptionValue[CharacterEncoding], impOpts = FilterRules[{o}, Except[First /@ Options[GitReadBlob]]]},
(* If the library can't read the blob, it says why and gives $Failed, which is not to be decoded or imported. *)
With[{readblob = Replace[GL`GitReadBlob[#, blob, Quiet@OptionValue["PathNameHint"]], Except[_String] :> Throw[$Failed, GitReadBlob]]&},
	Which[
		format === "String" && encoding === "UTF8",
			Module[{data=readblob["ByteString"]},
				Quiet[Check[
					FromCharacterCode[ToCharacterCode[data], encoding],
					data,
					$CharacterEncoding::utf8], $CharacterEncoding::utf8]
			],
		MemberQ[$ImportFormats, format],
			ImportString[readblob["ByteString"], format, CharacterEncoding->encoding, Sequence@@impOpts],
		format === "HeldExpressions",
			Module[{str},
				str = ImportString[readblob["ByteString"], "Text", CharacterEncoding->encoding];
				If[!StringQ[str], Throw[$Failed, GitReadBlob]];
				(* The blob may come from anyone, so parsing it must not run code in it. *)
				Replace[heldWithoutLinearSyntax[str], {
					HoldComplete[args___] :> DeleteCases[Map[HoldComplete, Unevaluated[{args}]], _[Null]],
					_Missing :> (Message[GitReadBlob::linearsyntax, blob]; $Failed)}]
			],
		True,
			Message[GitReadBlob::badformat, format]; $Failed
	]
]], GitReadBlob]


Options[GitWriteBlob] = {CharacterEncoding->"UTF8", "PathNameHint"->None};

(* returns a list of GitObjects *)
GitWriteBlob[repo_GitRepo, expr_, format_:"String", o:OptionsPattern[]] :=
Module[{encoding=Quiet@OptionValue[CharacterEncoding], expOpts = FilterRules[{o}, Except[First /@ Options[GitWriteBlob]]]},
With[{writeblob = GL`GitWriteBlob[repo["GitDirectory"], #1, Quiet@OptionValue["PathNameHint"], #2]&},
	Which[
		format === "String" && StringQ[expr] && encoding === "UTF8",
			writeblob["UTF8String", expr],
		MemberQ[$ExportFormats, format],
			writeblob["ByteString", ExportString[expr, format, CharacterEncoding->encoding, Sequence@@expOpts]],
		True,
			Message[GitWriteBlob::badformat, format]; $Failed
	]
]]


(* takes a repo, ref, and relative path, and returns a GitObject representing the blob for that path *)
GitFileBlob[repo_GitRepo, ref_String, relpath_String] := 
Module[{refobj, blob, expandedTree},
	refobj = blob = ToGitObject[repo, ref];
	If[blob === $Failed, Message[GitFileBlob::noref, repo, ref]; Return[$Failed]];
	Do[
		expandedTree = GitExpandTree[blob];
		blob = FirstCase[expandedTree, KeyValuePattern[{"Name" -> path, "Object" -> obj_}] :> obj, None];
		If[blob === None, Message[GitFileBlob::nopath, path, refobj]; Break[]];
		,
		{path, FileNameSplit[relpath]}
	];
	If[blob === None, $Failed, blob]
]

GitFileBlob[repo_GitRepo, commit_GitObject, relpath_String] :=
	GitFileBlob[repo, GitSHA[commit], relpath]


(* ::Subsection::Closed:: *)
(*Merge utilities*)


(*
In handleConflicts[conflict], conflict is an association with these keys:

"OurFileName"
"OurBlob"
"TheirFileName"
"TheirBlob"
"AncestorFileName"
"AncestorBlob"
"Repo"
"ConflictFunctions"

If the conflict handling is successful, return a new blob. Otherwise, return $Failed.
*)


(*
$DefaultConflictFunctions is an association containing fall-through settings. They
are ony reached if the "ConflictFunctions" in the conflict don't have any keys matching
the file names in question.
*)
$DefaultConflictFunctions = <|
	(__ ~~ ".nb") -> "StandardNotebookMerge"
|>;


Options[handleConflicts] = {};

(* Progress reports for Wolfram's internal StashLink tools. The symbols are looked up by name, so that the
   StashLink`Private` context isn't created in every session. *)
showProgress[args___] := Symbol["StashLink`Private`showProgress"][args];
showProgressQ := NameQ["StashLink`Private`$bankPrototypeUpdate"] && TrueQ[Symbol["StashLink`Private`$bankPrototypeUpdate"]];

extensionKeyQ[filename_String, key_String] :=
	With[{extension = StringDelete[key, StartOfString ~~ "."]},
		extension =!= "" && StringFreeQ[extension, "*" | "@" | "/" | "\\"] &&
		ToLowerCase[FileExtension[filename]] === ToLowerCase[extension]];
extensionKeyQ[_, _] := False;

handleConflicts[conflict_Association] :=
Catch[Module[{cf, cflog, ancestorfilename, cfkey, result},
	(* choose the conflict function based on the "AncestorFileName" *)
	cf = Join[
		Cases[Normal[conflict["ConflictFunctions"]], _Rule],
		Cases[Normal[$DefaultConflictFunctions], _Rule]
	];
	ancestorfilename = conflict["AncestorFileName"];
	Which[
		(* If there is no ancestor file name, do nothing *)
		!StringQ[ancestorfilename],
			Message[handleConflicts::noancfile]; Throw[$Failed, handleConflicts],
		(* If there's an exact match, use it. *)
		MemberQ[Keys[cf], ancestorfilename],
			cfkey = ancestorfilename,
		(* If a key is the file's extension, as documented (with or without the period, in any case), use it. *)
		(cfkey = SelectFirst[Keys[cf], extensionKeyQ[ancestorfilename, #]&, None]) =!= None,
			Null,
		(* If there's a string match, use the first one. *)
		cfkey = SelectFirst[Keys[cf], StringMatchQ[ancestorfilename, #]&, None];
		cfkey =!= None,
			Null,
		(* otherwise, there's no appropriate conflict function. Return $Failed *)
		True,
			Message[handleConflicts::noconfunc]; Throw[$Failed, handleConflicts]
	];

	cf = cflog = Lookup[cf, cfkey];
	(* If the conflict function resolves to a string, use the built-in conflictHandler with that string as the merge type *)
	Replace[cf, mergetype_String :> (cf = conflictHandler[#, mergetype]&)];

	(* if running the conflict function on this conflict returns anything other than a GitObject, return $Failed *)
	result = Replace[cf[conflict], Except[_Association] :> $Failed];
	If[showProgressQ,
		If[result === $Failed,
			showProgress["conflict not resolved via `1`", cflog, conflict],
			showProgress["`1` merged via `2`: `3`", result["FileName"], cflog, GitSHA @ result["Blob"]]
		]
	];
	result

], handleConflicts]


conflictHandler[conflict_Association, mergetype: "MessagesMerge"] := conflictHandler[conflict, "ChooseBothLines"]


(* "ChooseOurs" and "ChooseTheirs" are format-agnostic. Use "Byte" for universality. *)
conflictHandler[conflict_Association, mergetype: ("ChooseOurs" | "ChooseTheirs")] :=
Catch[Module[{repo, blob, format},
	repo = conflict["Repo"];
	blob = If[mergetype === "ChooseOurs", conflict["OurBlob"], conflict["TheirBlob"]];
	format = "Byte";
	If[MemberQ[{blob, repo}, _Missing],
		Message[handleConflicts::invassoc]; Throw[$Failed, conflictHandler]];

	blob = GitReadBlob[blob, format];
	<|
		"Blob" -> GitWriteBlob[repo, blob, format],
		"FileName" -> If[mergetype === "ChooseOurs", conflict["OurFileName"], conflict["TheirFileName"]]
	|>

], conflictHandler]


conflictHandler[conflict_Association, mergetype: "ChooseBothLines"] :=
Catch[Module[{ancestor, our, their, repo, format, aligned, merged},

	{ancestor, our, their, repo} = conflict /@ {"AncestorBlob", "OurBlob", "TheirBlob", "Repo"};
	If[MemberQ[{ancestor, our, their, repo}, _Missing],
		Message[handleConflicts::invassoc]; Throw[$Failed, conflictHandler]];
	If[Not[conflict["OurFileName"] === conflict["TheirFileName"] === conflict["AncestorFileName"]],
		Message[handleConflicts::invassoc]; Throw[$Failed, conflictHandler]];

	format = "String";
	{ancestor, our, their} = GitReadBlob[#, format]& /@ {ancestor, our, their};
	If[MemberQ[{ancestor, our, their}, Except[_String]],
		Message[handleConflicts::gitreadbloberr]; Throw[$Failed, conflictHandler]];

	{ancestor, our, their} = ImportString[#, "Lines"]& /@ {ancestor, our, their};
	If[MemberQ[{ancestor, our, their}, Except[_List]],
		Message[handleConflicts::importerr]; Throw[$Failed, conflictHandler]];

	aligned = NotebookTools`MultiAlignment[ancestor, our, their];

	merged = Flatten[Replace[aligned, {
			{a_List, b_List, a_List} (* changed by us *) :> b, 
			{a_List, a_List, b_List} (* changed by them *) :> b,
			{a_List, b_List, b_List} (* changed identically in both *) :> b, 
			{a_List, b_List, c_List} (* changed differently in both *) :> {b,c} }, {1}]];
	merged = ExportString[merged, "Lines"];

	<|
		"Blob" -> GitWriteBlob[repo, merged, format],
		"FileName" -> conflict["OurFileName"]
	|>

], conflictHandler]


(*
The "ChooseBothArguments" handler is intended for files which contain a single WL
expression with a common head. The merge will respect additions, deletions, or changes to
the top-level arguments of this head from either file, as long as there are no direct
conflicts, i.e. as long as an argument wasn't changed in two different ways.
*)
conflictHandler[conflict_Association, mergetype: "ChooseBothArguments" | "MergeLoad.m"] :=
Catch[Module[{ancestor, our, their, repo, format, heads, head, aligned, merged},

	{ancestor, our, their, repo} = conflict /@ {"AncestorBlob", "OurBlob", "TheirBlob", "Repo"};
	If[MemberQ[{ancestor, our, their, repo}, _Missing],
		Message[handleConflicts::invassoc]; Throw[$Failed, conflictHandler]];
	If[Not[conflict["OurFileName"] === conflict["TheirFileName"] === conflict["AncestorFileName"]],
		Message[handleConflicts::invassoc]; Throw[$Failed, conflictHandler]];

	format = "HeldExpressions";
	{ancestor, our, their} = GitReadBlob[#, format]& /@ {ancestor, our, their};

	(* check that each file contains a single WL expression with a common head *)
	heads = Replace[{ancestor, our, their},
		{{HoldComplete[h_[___]]} :> HoldComplete[h], _ -> Missing["Indeterminate"]}, {1}];
	If[Not @ MatchQ[DeleteDuplicates[heads], {HoldComplete[_]}],
		(Message[handleConflicts::incompatexprs, Row[Replace[heads, {
			HoldComplete[h_] :> StringTake[ToString[HoldComplete[h], InputForm], {14, -2}],
			_Missing -> "Indeterminate",
			other_ :> ToString[other, InputForm]}, {1}], ","]];
		 Throw[$Failed, conflictHandler])];
	head = First[heads];

	(* trasform {HoldComplete[head[___]]} into {___HoldComplete} *)
	{ancestor, our, their} = Replace[{ancestor, our, their},
		{HoldComplete[_[args___]]} :> HoldComplete /@ Unevaluated[{args}], {1}];

	aligned = NotebookTools`MultiAlignment[ancestor, our, their];

	merged = Flatten[Replace[aligned, {
			{a_List, b_List, a_List} (* changed by us *) :> b, 
			{a_List, a_List, b_List} (* changed by them *) :> b,
			{a_List, b_List, b_List} (* changed identically in both *) :> b, 
			{a: { }, b_List, c_List} (* added in both *) :> DeleteDuplicates[Join[b, c]],
			{a_List, b_List, c_List} (* changed differently in both *) :> (
				Message[handleConflicts::conflict]; Throw[$Failed, conflictHandler]) }, {1}]];

	(* transform {___HoldComplete} back into HoldComplete[head[___]] *)
	merged = Replace[{head, If[merged === {}, HoldComplete[], Join @@ merged]},
		{HoldComplete[h_], HoldComplete[args___]} :> HoldComplete[h[args]]];
	(* create the merged file's contents, as a string *)
	merged = Block[{Internal`$ContextMarks = True},
		StringReplace[ToString[merged, InputForm, PageWidth -> 90],
			StartOfString ~~ "System`HoldComplete[" ~~ ("\n" | " ") ... ~~ body___ ~~ "]" ~~ EndOfString :> body]];

	<|
		"Blob" -> GitWriteBlob[repo, merged, "String"],
		"FileName" -> conflict["OurFileName"]
	|>

], conflictHandler]


(* "StandardNotebookMerge" uses NotebookMerge3 to do a standard 3-way merge *)
conflictHandler[conflict_Association, mergetype: "StandardNotebookMerge"] :=
Catch[Module[{ancestor, our, their, repo, merged, notebookSignedQ},

	{ancestor, our, their, repo} = conflict /@ {"AncestorBlob", "OurBlob", "TheirBlob", "Repo"};
	If[MemberQ[{ancestor, our, their, repo}, _Missing],
		Message[handleConflicts::invassoc]; Throw[$Failed, conflictHandler]];
	If[Not[conflict["OurFileName"] === conflict["TheirFileName"] === conflict["AncestorFileName"]],
		Message[handleConflicts::invassoc]; Throw[$Failed, conflictHandler]];

	{ancestor, our, their} = GitReadBlob[#, "String"]& /@ {ancestor, our, their};
	If[MemberQ[{ancestor, our, their}, Except[_String]],
		Message[handleConflicts::gitreadbloberr]; Throw[$Failed, conflictHandler]];

	(* If any of the notebook files are signed, don't attempt the merge *)
	notebookSignedQ[str_String] :=
		StringLength[str] > 300 && StringContainsQ[StringTake[str, -300], "(* NotebookSignature"];
	If[AnyTrue[{ancestor, our, their}, notebookSignedQ],
		Message[handleConflicts::signednb]; Throw[$Failed, conflictHandler] ];

	StandardNotebookBlock[
		(* The notebooks may come from anyone, so they are not imported, which would run any code in them. *)
		{ancestor, our, their} = inertNotebook /@ {ancestor, our, their};
		If[MemberQ[{ancestor, our, their}, _Missing],
			Message[handleConflicts::notinert]; Throw[$Failed, conflictHandler]];
		If[MemberQ[{ancestor, our, their}, Except[_Notebook]],
			Message[handleConflicts::gitreadbloberr]; Throw[$Failed, conflictHandler]];

		merged = NotebookMerge3`NotebookMerge3[ancestor, our, their];
		If[!StringQ[merged],
			Message[handleConflicts::nbmergefail]; Throw[$Failed, conflictHandler]];
	];

	<|
		"Blob" -> GitWriteBlob[repo, merged, "Text"],
		"FileName" -> conflict["OurFileName"]
	|>

], conflictHandler]


(*
StandardNotebookBlock[expr] processes expr in a way that hopefully minimizes gratuitous changes to
notebook files processed during evaluation of expr.

This prevents Infinity from becoming DirectedInfinity[1], option settings from reevaluating, and
any unrecognized symbols are assumed to be in the System` context.
*)
SetAttributes[StandardNotebookBlock, HoldAllComplete];
StandardNotebookBlock[expr_] := 
	Block[{Rule, eRule, Infinity, $Context = "System`"},
		SetAttributes[{Rule}, HoldRest];
		(* Allow Rule to evaluate for some LHSs *)
		Rule[name:(LinkProtocol | CharacterEncoding), value_] := eRule[name, value] /; $eRule =!= True;
		eRule[name_, value_] := Block[{$eRule = True}, Rule[name, value]];
		expr
	]


(*
heldWithoutLinearSyntax[text] parses text as ToExpression[text, InputForm, HoldComplete] does, but without running
any code. Parsing evaluates linear syntax with \* (\!\(\*...\)) outside of strings, so each \! is replaced with
a placeholder character before parsing, and restored in strings afterwards. It gives Missing["NotInert"] for text
with a \! outside of strings, or which could give a \! or a backslash in another way, or which has the placeholder
already.

When text contains \!, linearSyntaxOutsideStringsQ pre-scans it before ToExpression so \! outside strings and comments
is refused before parsing (preventing bypasses via context names, MessageName, Slot, Get/Put/PutAppend, Information,
or syntax errors, and avoiding placeholder symbol/context interning in those cases). Because the lexer treats prefix ? before a quote or comment delimiter as raw Information syntax (not as a string
or comment delimiter) even mid-line, the scanner conservatively refuses ? followed by a quote, a closing comment
delimiter, or a multi-line, >200-character, or string-followed (* ... *) comment outside strings and comments when
the text also contains \! — which includes rare PatternTest forms such as x_?"str". Exotic prefix ? Information
forms starting with other punctuation or digits (such as ?;" or ?1") are refused after parsing by the Information
check below without evaluating any code.

The parser joins the lines of a line continuation (a backslash at the end of a line, and the spaces and tabs at the
start of the next one), also in the middle of an escape such as \:f7c1, so the text is checked with its line
continuations removed too. Removing them can make new ones (from a backslash before one), so they are removed again,
and the text is checked after each round. That can only refuse more text, never less. Text which still has a line
continuation after $lineContinuationRounds rounds is refused too: each round reads all of the text, and nested line
continuations (n backslashes, then n newlines) would take n rounds, so that a blob of a few hundred kilobytes took
minutes and gigabytes. Files have line continuations which take one round to remove, and very rarely two.
*)
$linearSyntaxStart = FromCharacterCode[16^^F7C1];
$linearSyntaxPlaceholder = FromCharacterCode[16^^FDD0];
$linearSyntaxUnsafeText = RegularExpression[
	"(?i)" <> $linearSyntaxStart <> "|" <> $linearSyntaxPlaceholder <>
	"|\\\\(:f7c1|\\|00f7c1|:fdd0|\\|00fdd0|:005c|\\.5c|\\|00005c|134|\\[RawBackslash\\])"];
$indentingNewLine = FromCharacterCode[16^^F3A3];
$lineContinuation = "\\" ~~ ("\r\n" | "\n" | "\r" | $indentingNewLine) ~~ (" " | "\t") ...;
$lineContinuationRounds = 8;
$lineContinuationRegex = "\\\\(?:\\r\\n|[\\n\\r" <> $indentingNewLine <> "])[ \\t]*";
(* Fast C-level match for ordinary files with balanced strings, non-nested/unsplit comments, and no \! or ambiguous ?
   outside strings/comments. Any non-matching text (or PCRE error) falls back to the full token scanner below. *)
$linearSyntaxFastSafe = RegularExpression[
	"(?s)\\A(?:[^\"\\\\(?*]++|\\((?!\\*|\\\\)|\\*(?!\\)|\\\\)|\\\\(?![!\"\\\\])|\\?(?![ \\t\\\\\"\\(*?\\r\\n])|" <>
	"\"(?:[^\"\\\\]++|\\\\.)*+\"|\\(\\*(?:[^*(]++|\\((?!\\*|\\\\)|\\*(?!\\)|\\\\))*+\\*\\))*+\\z"];
$linearSyntaxScanToken = RegularExpression[
	"\\\\\\\\!|\\\\\\\\|\\\\\"|\\\\!|" <>
	"(?<!\\?)\\?++(?:[ \\t]++|" <> $lineContinuationRegex <> ")*+(?:\"|\\((?:" <> $lineContinuationRegex <> ")*\\*(?!(?>[^\\r\\n]{0,200}?\\*\\))[ \\t]*+(?:[^ \\t\"]|$))|\\*(?:" <> $lineContinuationRegex <> ")*\\))|" <>
	"\\((?:" <> $lineContinuationRegex <> ")*\\*|\\*(?:" <> $lineContinuationRegex <> ")*\\)|\""];

(* Returns True if text has \! outside strings and comments, or constructs that can desync quote/comment scanning. *)
linearSyntaxOutsideStringsQ[text_String] :=
	If[Quiet[TrueQ[StringMatchQ[text, $linearSyntaxFastSafe]]],
		False,
		Catch[Module[{inString = False, commentDepth = 0},
			Scan[
				Function[tok,
					Which[
						inString,
							If[tok === "\"" || (StringStartsQ[tok, "?"] && StringEndsQ[tok, "\""]), inString = False],
						commentDepth > 0,
							Which[
								StringEndsQ[tok, "*"], commentDepth++,
								StringEndsQ[tok, ")"], commentDepth--
							],
						tok === "\"",
							inString = True,
						StringStartsQ[tok, "("],
							commentDepth = 1,
						tok === "\\!" || tok === "\\\\!" || tok === "\\\"" || StringStartsQ[tok, "?"],
							Throw[True, linearSyntaxOutsideStringsQ]
					]
				],
				Quiet[Check[StringCases[text, $linearSyntaxScanToken], Throw[True, linearSyntaxOutsideStringsQ]]]
			];
			inString || commentDepth > 0
		], linearSyntaxOutsideStringsQ]
	];

$linearSyntaxHasUpEvalSafeQ =
	MemberQ[Attributes[System`Private`HasUpEvaluationsQ], HoldAllComplete];

SetAttributes[symbolHasPlaceholderQ, HoldAllComplete];
symbolHasPlaceholderQ[sym_Symbol] :=
	Replace[
		If[$linearSyntaxHasUpEvalSafeQ && !TrueQ[System`Private`HasUpEvaluationsQ[sym]],
			{Context[Unevaluated[sym]], SymbolName[Unevaluated[sym]]},
			Quiet[Replace[
				Internal`InheritedBlock[{Context, SymbolName},
					Unprotect[Context, SymbolName];
					SetAttributes[{Context, SymbolName}, HoldAllComplete];
					{Context[sym], SymbolName[sym]}
				],
				{p:{_String, _String} :> p, _ -> $Failed}]]],
		{{ctx_String, name_String} :>
			StringContainsQ[name, $linearSyntaxPlaceholder] || StringContainsQ[ctx, $linearSyntaxPlaceholder],
		 _ :> False}];

heldWithoutLinearSyntax[text_String] :=
	Module[{joined, held, syms},
		(* the text, and the text after each round of removing line continuations, until none are left, or for at most
		   $lineContinuationRounds rounds *)
		joined = NestWhileList[StringReplace[#, $lineContinuation -> ""]&, text, UnsameQ, 2, $lineContinuationRounds];
		If[AnyTrue[joined, StringContainsQ[#, $linearSyntaxUnsafeText]&] ||
				StringContainsQ[Last[joined], $lineContinuation] ||
				(StringContainsQ[text, "\\!"] && linearSyntaxOutsideStringsQ[text]),
			Return[Missing["NotInert"]]];
		held = ToExpression[StringReplace[text, "\\!" -> "\\:fdd0"], InputForm, HoldComplete];
		If[StringContainsQ[text, "\\!"],
			(* a \! outside of strings, which ends up in a symbol name, context, or Information pattern; check each
			   distinct symbol once with HoldAllComplete so even wildcard UpValues (_[sym] := ...) cannot fire. *)
			syms = DeleteDuplicates[Cases[held,
				s_Symbol /; !MatchQ[HoldComplete[s], HoldComplete[_[___]]] :> HoldComplete[s],
				{0, Infinity}, Heads -> True]];
			If[AnyTrue[syms, Replace[#, HoldComplete[s_] :> symbolHasPlaceholderQ[s]]&] ||
				!FreeQ[held, HoldPattern[Information[s_String, ___]] /;
					!MatchQ[HoldComplete[s], HoldComplete[_[___]]] &&
					StringContainsQ[s, "\"" | "(*" | "*)" | $linearSyntaxPlaceholder]],
				Return[Missing["NotInert"]]];
			(* _String also matches expressions such as String[code], which StringReplace would evaluate. *)
			held = held /. s_String /; !MatchQ[HoldComplete[s], HoldComplete[_[___]]] :> With[{restored = StringReplace[s,
				{"\\:fdd0" :> "\\!", $linearSyntaxPlaceholder :> $linearSyntaxStart}]}, restored /; True]];
		held
	];
heldWithoutLinearSyntax[_] := $Failed;

(*
inertNotebook[str] gives the notebook expression in the notebook file contents str, as importing it in
StandardNotebookBlock would, but without running any code in it. It gives $Failed if str is not a notebook, and
Missing["NotInert"] if reading it could run code, rather than only rebuild the notebook from data.

It must be used in StandardNotebookBlock, and its result must not leave it: the values of rules hold code only
there, and evaluating the notebook outside of it would run that code.

The code which runs in StandardNotebookBlock uses :> rather than -> for rules whose right-hand sides are to be
evaluated, as Rule holds them there.
*)
inertNotebook[str_String] :=
	Module[{held},
		held = Quiet[heldWithoutLinearSyntax[StringReplace[str, "\r\n" -> "\n"] (* as importing does *)]];
		If[MissingQ[held], Return[held]];
		held = Replace[held, h_HoldComplete :> DeleteCases[h, Null]];
		Which[
			!MatchQ[held, HoldComplete[Notebook[_List, ___]]], $Failed,
			!inertExpressionQ[held], Missing["NotInert"],
			True, ReleaseHold[held]
		]
	]


(*
inertExpressionQ[HoldComplete[expr]] tests whether evaluating expr in StandardNotebookBlock can only rebuild expr
from data, without running code. Each part of expr which is evaluated must be a string, a number, a symbol without
a value, CompressedData of such an expression, or an expression whose head is a symbol in $inertNotebookHeads
(given with its context, unless it is System`), or Association, Rule or RuleDelayed.
*)
$inertNotebookHeads = {"ActionMenuBox", "AdjustmentBox", "AnimatorBox", "Arrow3DBox", "ArrowBox", "Axis3DBox",
	"AxisBox", "BezierCurve3DBox", "BezierCurveBox", "BoxData", "BSplineCurve3DBox", "BSplineCurveBox",
	"BSplineSurface3DBox", "ButtonBox", "Cell", "CellGroupData", "CheckboxBox", "CircleBox", "CMYKColor",
	"ColorSetterBox", "ConeBox", "ConicHullRegion3DBox", "ConicHullRegionBox", "CounterBox", "CuboidBox",
	"CylinderBox", "Directive", "DiskBox", "Dynamic", "DynamicBox", "DynamicModuleBox", "DynamicWrapperBox",
	"ErrorBox", "EventHandlerTag", "FrontEnd`FileName", "FilledCurveBox", "FormBox", "FractionBox", "FrameBox",
	"Function", "GeometricTransformation3DBox", "GeometricTransformationBox", "Graphics3DBox", "GraphicsBox",
	"GraphicsComplex3DBox", "GraphicsComplexBox", "GraphicsData", "GraphicsGridBox", "GraphicsGroup3DBox",
	"GraphicsGroupBox", "GrayLevel", "GridBox", "HexahedronBox", "HoldComplete", "Hue", "InputFieldBox", "Inset3DBox",
	"InsetBox", "InterpretationBox", "Dataset`InterpretDataset", "InterpretTemplate", "ItemBox", "JoinedCurveBox",
	"LabeledGraphicsBox", "Line3DBox", "LineBox", "List", "ListPickerBox", "LocatorBox", "LocatorPaneBox",
	"MouseAppearanceTag", "NamespaceBox", "Notebook", "Opacity", "OpenerBox", "OptionValueBox", "OutputFormData",
	"OverlayBox", "OverscriptBox", "PaneBox", "PanelBox", "PaneSelectorBox", "Point3DBox", "PointBox", "Polygon3DBox",
	"PolygonBox", "PolyhedronBox", "PopupMenuBox", "PrismBox", "ProgressIndicatorBox", "PyramidBox", "RadicalBox",
	"RadioButtonBox", "Raster3DBox", "RasterBox", "RawData", "RectangleBox", "RGBColor", "RotationBox", "RowBox",
	"SetterBox", "Slider2DBox", "SliderBox", "SphereBox", "SqrtBox", "StyleBox", "StyleData", "SubscriptBox",
	"SubsuperscriptBox", "SuperscriptBox", "TableViewBox", "TabViewBox", "TagBox", "TemplateBox", "TemplateSlot",
	"TetrahedronBox", "Text3DBox", "TextBox", "TextData", "TogglerBox", "TooltipBox", "TubeBezierCurveBox", "TubeBox",
	"TubeBSplineCurveBox", "UnderoverscriptBox", "UnderscriptBox", "ValueBox"};

inertExpressionQ[held_HoldComplete] :=
	Block[{$inertHeads = <||>},
		Catch[Module[{stack = {held, {}}, expr},
			While[stack =!= {},
				{expr, stack} = stack;
				Scan[(stack = {#, stack})&, Replace[evaluatedParts[expr], $Failed :> Throw[False, inertExpressionQ]]]
			];
			True
		], inertExpressionQ]
	]

(* evaluatedParts[HoldComplete[expr]] gives the parts of expr which evaluating expr evaluates, each in HoldComplete,
   if evaluating expr does nothing else but rebuild it from them. Otherwise, it gives $Failed. Patterns like _String
   also match expressions such as String[...], which is why atoms are tested with AtomQ, without evaluating them. *)
evaluatedParts[HoldComplete[atom:(_String | _Integer | _Real)]] /; AtomQ[Unevaluated[atom]] := {};
evaluatedParts[HoldComplete[symbol_Symbol]] /; AtomQ[Unevaluated[symbol]] :=
	If[StringStartsQ[SymbolName[Unevaluated[symbol]], "$"] || Quiet[OwnValues[symbol]] =!= {} ||
		MemberQ[Attributes[symbol], Stub], $Failed, {}];
evaluatedParts[HoldComplete[CompressedData[data_String]]] /; AtomQ[Unevaluated[data]] :=
	Replace[Quiet[Uncompress[data, HoldComplete]], {uncompressed:HoldComplete[_] :> {uncompressed}, _ :> $Failed}];
(* the tag of a TagBox in a Manipulate output, which has a value only with more arguments *)
evaluatedParts[HoldComplete[Manipulate`InterpretManipulate[n_Integer]]] /; AtomQ[Unevaluated[n]] := {};
(* Association evaluates its arguments, though it holds them. *)
evaluatedParts[HoldComplete[Association[args___]]] := HoldComplete /@ Unevaluated[{args}];
(* In StandardNotebookBlock, Rule holds its value, as RuleDelayed does, unless it is a CharacterEncoding or a
   LinkProtocol setting. The value is checked as if it were evaluated if the left-hand side might evaluate to one
   of those, or if it is a rule, which NotebookMerge3 might delete. *)
evaluatedParts[HoldComplete[(Rule | RuleDelayed)[lhs_, rest___]]] :=
	If[MatchQ[Unevaluated[lhs], CharacterEncoding | LinkProtocol | _CompressedData | _Rule | _RuleDelayed],
		HoldComplete /@ Unevaluated[{lhs, rest}],
		heldParts[{HoldComplete[lhs]}, HoldComplete /@ Unevaluated[{rest}]]];
(* The same goes for the first argument of other heads which hold the rest of their arguments, if it is a rule or
   CompressedData, which might evaluate to one. A Sequence in the first argument of a head which holds only that
   one would take the rest of its arguments out of it. *)
evaluatedParts[HoldComplete[head_Symbol[args___]]] /; AtomQ[Unevaluated[head]] && inertHeadQ[head] :=
	With[{parts = HoldComplete /@ Unevaluated[{args}], attributes = Attributes[head]},
		With[{first = Take[parts, Min[1, Length[parts]]], rest = Drop[parts, Min[1, Length[parts]]]},
			Which[
				MemberQ[attributes, HoldAllComplete], {},
				MemberQ[attributes, HoldAll], heldParts[{}, parts],
				MemberQ[attributes, HoldFirst],
					If[MatchQ[first, {HoldComplete[_Sequence]}], $Failed, heldParts[rest, first]],
				MemberQ[attributes, HoldRest] && !MatchQ[first, {HoldComplete[_Rule | _RuleDelayed | _CompressedData]}],
					heldParts[first, rest],
				True, parts
			]]];
evaluatedParts[_] := $Failed;

(* Evaluate takes effect in arguments which are held, unless they are held completely. So does an Evaluate which a
   Sequence splices into them, once the expression is evaluated again after a change, as NotebookMerge3 makes.
   Unevaluated, and a Sequence in a Sequence, are not expected there either. *)
heldParts[evaluated_List, held_List] :=
	If[MemberQ[held, HoldComplete[_Evaluate | _Unevaluated | Sequence[___, _Evaluate | _Unevaluated | _Sequence, ___]]],
		$Failed, evaluated];

(* The heads in $inertNotebookHeads have no definitions, but check that none were given to them. *)
SetAttributes[inertHeadQ, HoldAllComplete];
inertHeadQ[head_Symbol] :=
	Replace[$inertHeads[HoldComplete[head]], _Missing :> ($inertHeads[HoldComplete[head]] =
		MemberQ[$inertNotebookHeads,
			StringDelete[Context[Unevaluated[head]], StartOfString ~~ "System`"] <> SymbolName[Unevaluated[head]]] &&
		DownValues[head] === {} && SubValues[head] === {} && FreeQ[Attributes[head], Stub])];


(*
TODO:
Three-way merging of stylesheets could be more forgiving than "StandardNotebookMerge".
* The order of StyleData cells in the notebook can be mostly ignored.
* The order of options within a particular StyleData cell can be ignored.
* Merging different changes into the same StyleData cell is feasible, as long as there
are no direct conflicts for individual option setting changes.
*)


conflictHandler[conflict_Association, mergetype_] := (Message[conflictHandler::unknownmergetype, mergetype]; $Failed)


(* ::Subsection::Closed:: *)
(*ViewConflict*)


ViewConflict[conflict_Association] := 
	Module[{shas, blobs, strings, filename, headings},
		filename = conflict["AncestorFileName"];
		If[!StringQ[filename], Return["Merge failed because a common ancestor was not supplied."]];
		blobs = conflict /@ {"AncestorBlob", "OurBlob", "TheirBlob"};
		strings = GitReadBlob /@ blobs;
		headings = MapThread[
			Replace[GitSHA[#1], {str_String :> #2 <> "("<>StringTake[str, 8]<>")", _ -> #2}]&,
			{blobs, {"Ancestor ", "Ours ", "Theirs "}}];
		viewConflict[strings[[1]], strings[[2]], strings[[3]], headings]
	] /; $Notebooks;

ViewConflict[conflict_Association] := (Message[FrontEndObject::notavail]; $Failed)


viewConflict[string1_, string2_, string3_, headings_] :=
Module[{blank, added, removed, edited, unchanged, conflict, abbrev, same, n = 3,
		formatRows, rows, icon, appearanceElements, columns},
	blank[x_: ""] := Item[x, Background -> GrayLevel[0.9]];
	added[x_] := Item[x, Background -> LightGreen];
	removed[x_] := Item[x, Background -> LightGray];
	edited[x_] := Item[x, Background -> LightGreen];
	unchanged[x_] := Item[x, Background -> LightGray];
	conflict[x_] := Item[x, Background -> LightOrange, FrameStyle -> Red];
	abbrev[x_] := Item[Style[Row[{"\[LeftSkeleton]", Length[x] - 2 n , "\[RightSkeleton]"}], FontColor -> White, FontSize -> Smaller], Background -> Gray];
	same[x_] := x;
	
	icon[type_, tip_] := Tooltip[icon[type], tip];
	icon["added"] = Style["\[FilledCircle]", FontColor -> Darker @ Green];
	icon["removed"] = Style["\[FilledCircle]", FontColor -> Gray];
	icon["edited"] = Style["\[FilledCircle]", FontColor -> Darker @ Green];
	icon["conflict"] = Style["\[FilledUpTriangle]", Red];
	icon["same"] = Style["\[CenterDot]", FontColor -> LightGray];
	
	appearanceElements = {"RowLabels", "Ancestor", "Headings"};
	columns = Intersection[appearanceElements, {"RowLabels", "Ancestor"}];
	
	formatRows[{label_, typea_, typeb_, typec_}, {a_List, b_List, c_List}] := 
	With[{len = Max[Length /@ {If[MemberQ[columns, "Ancestor"], a, {}], b, c}]},
		Transpose[{
			If[MemberQ[columns, "RowLabels"], Table[label, len], Nothing],
			If[MemberQ[columns, "Ancestor"], PadRight[typea /@ a, len, blank[]], Nothing],
			PadRight[typeb /@ b, len, blank[]],
			PadRight[typec /@ c, len, blank[]]
		}]
	];	

	rows = Switch[#,
		{{a__}, {b__}, {a__}}, formatRows[{icon["edited", "edited in ours"], unchanged, edited, unchanged}, #],
		{{a__}, {a__}, {b__}}, formatRows[{icon["edited", "edited in theirs"], unchanged, unchanged, edited}, #],
		{{a__}, {b__}, {b__}}, formatRows[{icon["edited", "edited in both ours and theirs"], unchanged, edited, edited}, #],
		{{a__}, {b__}, {c__}}, formatRows[{icon["conflict", "Conflicting edits in ours and theirs"], unchanged, conflict, conflict}, #],

		{{}, {b__}, {}}, formatRows[{icon["added", "added in ours"], blank, added, blank}, #],
		{{}, {}, {c__}}, formatRows[{icon["added","added in theirs"], blank, blank, added}, #],
		{{}, {b__}, {b__}}, formatRows[{icon["added","added in both ours and theirs"], blank, added, added}, #],
		{{}, {b__}, {c__}}, formatRows[{icon["conflict", "Conflicting additions in ours and theirs"], blank, conflict, conflict}, #],

		{{a__}, {}, {a__}}, formatRows[{icon["removed", "removed from ours"], removed, blank, removed}, #],
		{{a__}, {a__}, {}}, formatRows[{icon["removed", "removed from theirs"], removed, removed, blank}, #],
		{{a__}, {}, {}}, formatRows[{icon["removed", "removed from both ours and theirs"], removed, blank, blank}, #],

		{{a__}, {b__}, {}}, formatRows[{icon["conflict", "Conflict: edited in ours, removed from theirs"], unchanged, conflict, conflict}, #],
		{{a__}, {}, {c__}}, formatRows[{icon["conflict", "Conflict: removed from ours, edited in theirs"], unchanged, conflict, conflict}, #],

		{a_List, b_List, c_List}, formatRows[{icon["conflict", "Conflict"], unchanged, conflict, conflict}, #],

		{else__}, formatRows[{icon["same"], same, same, same}, {#, #, #}& @ If[Length[#] < (2 n + 2), #, Join[Take[#, n], {abbrev[#]}, Take[#, -n]]]]
	] & /@ (NotebookTools`MultiAlignment @@ Map[StringSplit[#, {"\r\n", "\n", "\r"}]&, {string1, string2, string3}]);
	
	If[headings =!= None,
		PrependTo[rows, {Item[#, Alignment -> Center, BaseStyle -> {"ControlStyle", FontColor -> White}, Background -> GrayLevel[0.3]]& /@ {
			If[MemberQ[columns, "RowLabels"], "", Nothing],
			If[MemberQ[columns, "Ancestor"], headings[[1]], Nothing],
			headings[[2]],
			headings[[3]]
		}}]
	];
	
	Grid[
		Sequence @@@ rows,
		ItemSize -> If[MemberQ[columns, "RowLabels"], {{Automatic, {Fit}}, Automatic}, Fit],
		Alignment -> Left,
		Frame -> {All, None},
		FrameStyle -> LightGray
	]
]


(* ::Subsection::Closed:: *)
(*Typeset rules*)


giticon = Graphics[{EdgeForm[Gray],
	Gray, Thickness[0.1], Line[{{0,0},{5,0}}], Line[{{0,0},{5,-3}}],
	LightGray, Disk[{0,0},1], Disk[{5,0},1], Green, Disk[{5,-3},1]}, ImageSize -> 15];


BoxForm`MakeConditionalTextFormattingRule[GitRepo];

GitRepo /: MakeBoxes[GitRepo[assoc_Association], fmt_] :=
With[{
	icon = ToBoxes[giticon],
	name = Replace[assoc @ If[assoc @ "BareQ", "GitDirectory", "WorkingDirectory"], {a_String :> ToBoxes[a, fmt], _ :> MakeBoxes[assoc, fmt]}],
	tooltip = ToString[GitRepo[assoc], InputForm]},

	TemplateBox[{MakeBoxes[assoc, fmt]}, "GitRepo",
			DisplayFunction -> (
				TooltipBox[PanelBox[GridBox[{{icon, name}}, BaselinePosition -> {1,2}],
					FrameMargins -> 5, BaselinePosition -> Baseline], tooltip]&)]
]

GitRepo /: Format[GitRepo[assoc_Association], OutputForm] := 
	StringJoin["GitRepo[<", Lookup[assoc, "WorkingDirectory", ""], ">]"]


BoxForm`MakeConditionalTextFormattingRule[GitObject];

GitObject /: MakeBoxes[obj:GitObject[sha_String, repo_GitRepo], fmt_] :=
Block[{shortsha, dir, type, bg, display},
	(*
		String and GitRepo are typically inert, so perhaps the evaluation leaks 
		here aren't that serious.
	*)
	shortsha = StringTake[sha, Min[8, StringLength[sha]]];
	dir = GitProperties[repo, "WorkingDirectory"];
	type = Replace[GitType[obj], Except[_String] :> "UnknownType"];
	If[type === "Tag", shortsha = GitProperties[obj, "TagName"]];

	bg = Switch[type,
		"Commit" | "Tag", Lighter[Green, 0.9],
		"Tree" | "Blob", Lighter[Purple, 0.9],
		"OffsetDelta" | "ObjectDelta", Lighter[Orange, 0.9],
		_, Lighter[Red, 0.9]
	];

	display = Tooltip[
		Framed[
			Row[{Style[type, Italic], ": ", shortsha, "\[Ellipsis]"}],
			Background -> bg,
			BaselinePosition -> Baseline,
			BaseStyle -> "Panel",
			FrameMargins -> {{5,5},{3,3}},
			FrameStyle -> GrayLevel[0.8],
			RoundingRadius -> 5
		],
		Row[{type, " in ", dir, ": ", Style[sha, Bold]}]
	];
	
	(* should probably recast this as a TemplateBox eventually *)
	With[{boxes = ToBoxes[display, fmt]},
		InterpretationBox[boxes, obj]
	]
]


(* ::Subsection::Closed:: *)
(*propertiesPanel*)


propertiesPanel[repo_GitRepo] := propertiesPanel[repo, GitProperties[repo]]

propertiesPanel[repo_GitRepo, properties_Association] := 
	Panel[Column[Flatten[{
		Item[Style["GitRepo Properties:", Bold], Alignment -> Center],
		Column[{
			Style["Working Directory:", Bold],
			properties["WorkingDirectory"]
		}],
		Column[{
			Style["Local Branches:", Bold],
			Replace[properties["LocalBranches"], { branches: {__} :> branchHierarchy[repo, "", branches], _ :> "-none-"}]
		}],
		Column[{
			Style["Remote Branches:", Bold],
			Replace[properties["RemoteBranches"], { branches: {__} :> branchHierarchy[repo, "", branches], _ :> "-none-"}]
		}],
		Column[Flatten[{
			Style["Remotes:", Bold],
			Replace[properties["Remotes"], {
				remotes_Association :>
					Table[
						OpenerView[{remote, Grid[List @@@ Normal[remotes[remote]], Alignment -> Left]}, False, Method -> "Active"],
						{remote, Keys[remotes]}
					],
				_ -> {"-none-"}
			}]
		}]],

		OpenerView[{
			Style["Other Properties:", Bold],
			Grid[
				Replace[
					DeleteCases[List @@@ Normal[properties], {("LocalBranches" | "RemoteBranches" | "Remotes" | "WorkingDirectory"), _}],
					{"Tags", tags: {_, __}} :> {"Tags", OpenerView[{Row[{Length[tags], " tags"}, BaseStyle -> Italic], Column[truncatedList[tags]]}, False]},
					{1}
				],
				Alignment -> Left
			]}, True],

		(* A bare repo has no status, which isn't worth a message here. *)
		Replace[Quiet[GitStatus[repo]], {
			status_Association :> OpenerView[{Style["Status:", Bold], truncatedStatusGrid[status]}, False],
			_ -> {}
		}]

	}], Spacings -> 1.5, Dividers -> {{},{False,False,{True},False}}, FrameStyle -> LightGray, ItemSize -> Full]]

propertiesPanel[repo_GitRepo, _] := Panel[Row[{"No properties found for ", repo}]]


truncatedStatusGrid[status_Association] :=
	Module[{key, list, length, label, content},
		Grid[(
				key = First[#];
				list = Last[#];
				length = Length[list];
				label = Row[{length, " ", Pluralize[{"file", "files"}, length]}, BaseStyle -> Italic];
				truncatedList[list];
				content = If[list === {}, label, OpenerView[{label, Column[list]}, False]];
				{key, content}
			)& /@ Normal[status],
			Alignment -> Left
		]
	]

truncatedList[list_] := With[{length = Length[list], max = 10, crossover = 15},
	If[length > crossover, Append[Take[list, max], Row[{"and ", length-max, " more\[Ellipsis]"}, BaseStyle -> Italic]], list] ]


propertiesPanel[obj_GitObject] := propertiesPanel[obj, GitProperties[obj]]

propertiesPanel[obj_GitObject, properties_Association] :=
	Panel[Grid[
		Join[
			{{Item[Style["GitObject Properties:", Bold], Alignment -> Center], SpanFromLeft}},
			List @@@ Normal[properties]
		],
		Alignment -> Left
	]]

propertiesPanel[obj_GitObject, _] := Panel[Row[{"No properties found for ", obj}]]


(* ::Subsection::Closed:: *)
(*Palette work*)


(*
Ultimate goals:

1. Merging pull requests in the right way (via cherry picking and rebase) rather than 
via merge commits (which (a) leave a tangled history, and (b) use a horrible message for the
merge commit).

2. Automatic handling of / knowledge of WRI-specific collections of repos. Eg: the collection
of repos that are needed to build the front end. You shouldn't need to go to a twiki to find
that out.

3. Automatic merging / building of an executable from a manifest file which lists multiple
branches for each repo, with some common sense about merge failures. (Eg, when merging
branches a, b, and c into repo x, first merge a, then b, then c. If there were merge failures
for any particular branch, back out that branch's merge and continue with the next one.)
*)


(* 
GitRepoList returns a list whose elements are any of:
Menu[label, list of elements]
MenuItem[path]
MenuItem[label, path, opts]
path
*)

GitRepoList[a_List] := (CurrentValue[$FrontEnd, {"PrivateFrontEndOptions", "InterfaceSettings", "GitLink", "RepoList"}] = a);

GitRepoList[] := CurrentValue[$FrontEnd, {"PrivateFrontEndOptions", "InterfaceSettings", "GitLink", "RepoList"}, {}]

GitRepoList["Flat"] := GitRepoList["Flat", GitRepoList[]]

GitRepoList["Flat", list_List] := Flatten[list //. {Menu[_, a_List] :> a, MenuItem[path_] :> path, MenuItem[label_, path_, ___] :> path}]


addRepoToViewer[Dynamic[repo_]] := Replace[
	SystemDialogInput["Directory", WindowTitle -> "Select a directory containing a git repository"],
	a_String :> If[GitRepoQ[a],
		(GitRepoList[Append[GitRepoList[], AbsoluteFileName[a]]]; repo = GitOpen[a]),
		(Message[GitOpen::badrepo, a]; repo = None)
	]
]


ManageGitRepoList[] := CreateDocument[ExpressionCell[Defer[CurrentValue[$FrontEnd, {"PrivateFrontEndOptions", "InterfaceSettings", "GitLink", "RepoList"}] = #], "Input"]]& @ GitRepoList[]


viewerToolbar[Dynamic[repo_], Dynamic[branch_]] :=
	Grid[{Button[#, Enabled -> False]& /@ {"Fetch", "Pull", "Push", "Branch", "Merge", "Commit", "Reveal", "Help"}}, ItemSize -> Full]


chooseRepositoryMenu[Dynamic[repo_]] := 
	ActionMenu["Repositories",
		Flatten[{
			(Row[{FileNameTake[#], Style[" \[LongDash] " <> FileNameDrop[#], FontColor -> Gray]}] :> (repo = GitOpen[#]))& /@ GitRepoList["Flat"],
			If[GitRepoList["Flat"] === {}, {}, Delimiter],
			"Browse\[Ellipsis]" :> addRepoToViewer[Dynamic[repo]],
			Delimiter,
			"Manage Repository List\[Ellipsis]" :> ManageGitRepoList[]
		}],
		Method->"Queued"
	]


viewerSummaryColumn[Dynamic[repo_], Dynamic[branch_]] := chooseRepositoryMenu[Dynamic[repo]] /; repo === None

viewerSummaryColumn[Dynamic[repo_], Dynamic[branch_]] :=
Module[{props = GitProperties[repo]},
	Column[Flatten[{
		chooseRepositoryMenu[Dynamic[repo]],
		Grid[{{
			Style[props @ "WorkingDirectory", Larger],
			Button[
				Dynamic[RawBoxes @ FEPrivate`FrontEndResource["FEBitmaps", "CircleXIcon"]],
				repo = None,
				Appearance -> None]
		}}],
		Column[{
			Style["Local Branches:", Bold],
			Replace[props @ "LocalBranches", { branches: {__} :> branchHierarchy[Dynamic[repo], Dynamic[branch], branches], _ :> "-none-"}]
		}],
		Column[{
			Style["Remote Branches:", Bold],
			Replace[props @ "RemoteBranches", { branches: {__} :> branchHierarchy[Dynamic[repo], Dynamic[branch], branches], _ :> "-none-"}]
		}],

		Grid[Join[
				{{Style["Other Properties:", Bold], SpanFromLeft}},
				DeleteCases[List @@@ Normal[props], {("LocalBranches" | "RemoteBranches" | "Remotes"), _}],
				{{"Remotes", Replace[props @ "Remotes", { remotes_Association :> Tooltip[Keys[remotes], remotes], _ -> {} }]}}
			],
			Alignment -> Left
		]
	}], Spacings -> 2, Dividers -> Center, FrameStyle -> LightGray, ItemSize -> Full]
]


branchicon = Graphics[{EdgeForm[Gray],
	Gray, Thickness[0.1], Line[{{0,0},{5,0}}], Line[{{0,0},{5,-3}}],
	LightGray, Disk[{0,0},1], Disk[{5,0},1], Green, Disk[{5,-3},1]}, ImageSize -> 15];

branchopenericon = Dynamic[RawBoxes[FEPrivate`ImportImage[FrontEnd`ToFileName[{"Popups", "CodeCompletion"}, "MenuItemDirectoryTiny.png"]]]];

(* Dynamic arguments *)
formatBranch[Dynamic[repo_], Dynamic[branch_], {prefix___, name_}] := 
With[{branchname = StringJoin[Riffle[{prefix, name}, "/"]]},
	Button[
		Row[{branchicon, " ", Tooltip[name, branchname]}, BaseStyle -> Dynamic[If[CurrentValue["MouseOver"] || branch === branchname, FontColor -> RGBColor[0,0.67,0], {}]]],
		branch = branchname,
		Appearance -> None,
		BaseStyle -> {},
		DefaultBaseStyle -> {}
	]
]
(* non-Dynamic argumens *)
formatBranch[repo_, branch_, {prefix___, name_}] := Row[{branchicon, " ", Tooltip[name, FileNameJoin[{prefix, name}]]}]


formatBranchOpener[repo_, branch_, {above___, here_}, allbranches_] := 
	OpenerView[{
		Row[{branchopenericon, " ", here}],
		Column[
			Module[{branches, subbranches},
				branches = Cases[allbranches, {above, here, name_} :> {above, here, name}];
				subbranches = Cases[allbranches, {above, here, next_, __} :> {above, here, next}];
				Join[
					formatBranch[repo, branch, #]& /@ Union[branches],
					formatBranchOpener[repo, branch, #, allbranches]& /@ Union[subbranches]
				]
			],
			BaselinePosition -> {1,1},
			ItemSize -> Full
		]
	}]

branchHierarchy[Dynamic[repo_], Dynamic[branch_], prop_String] := branchHierarchy[Dynamic[repo], Dynamic[branch], GitProperties[repo, prop]]

branchHierarchy[repo_, branch_, branchList: {___String}] := 
Module[{allbranches = StringSplit[branchList, "/"], branches, subbranches},
	branches = Cases[allbranches, {_}];
	subbranches = Cases[allbranches, {base_, __} :> {base}];
	Column[
		Join[
			formatBranch[repo, branch, #]& /@ Union[branches],
			formatBranchOpener[repo, branch, #, allbranches]& /@ Union[subbranches]
		],
		BaselinePosition -> {1,1},
		ItemSize -> Full
	]
]


viewerDetailView[Dynamic[repo_], Dynamic[branch_], Dynamic[tab_]] :=
	If[repo === None,
		Style["No repository selected", LightGray],
		TabView[
			{
				{"Status", "Status" -> repoStatusGrid[repo]},
				{"Branch", branch -> branchHistoryGrid[repo, branch, GitRange[repo, branch, Not["origin/master"]]]}
			},
		Dynamic[tab],
		ImageSize -> Scaled[1]]
	]


repoStatusGrid[repo_] := 
Grid[
	Join[
		{{Style["Status:", Bold], SpanFromLeft}},
		Replace[Quiet[GitStatus[repo]], {status_Association :> List @@@ Normal[status], _ -> {}}]
	],
	Alignment -> Left
]


branchHistoryGrid[repo_, branch_, commits: {__}] :=
Grid[
	{
		Tooltip[DateString[#AuthorTime, "DateShort"], DateString[#AuthorTime, "DateTime"]],
		Tooltip[#AuthorName, #AuthorEmail],
		If[#Summary === #Message, #Summary, Tooltip[#Summary, #Message]],
		Tooltip[StringTake[#SHA, 8], Dataset[#]]
	}& /@ (GitProperties /@ commits),
	Alignment -> Left,
	BaseStyle -> {"TextStyling", LinebreakAdjustments -> {1., 10, 1, 0, 1}},
	(*Spacings \[Rule] {1,1},*)
	Dividers -> {Center, Center},
	FrameStyle -> LightGray
]

branchHistoryGrid[repo_, branch_, commits: {}] := Row[{"No commits found in ", Defer[GitRange[repo, branch, Not["origin/master"]]]}]


RepoViewer[] := 
DynamicModule[{repo = None, branch = "origin/HEAD", tab = "Status"},
	Dynamic[
		Grid[{
			{
				Pane[viewerToolbar[Dynamic[repo], Dynamic[branch]], ImageMargins -> 10],
				SpanFromLeft
			},
			{
				Pane[viewerSummaryColumn[Dynamic[repo], Dynamic[branch]], ImageMargins -> 10, ImageSize -> {{250},{Automatic}}],
				Dynamic[
					Item[Pane[viewerDetailView[Dynamic[repo], Dynamic[branch], Dynamic[tab]], ImageMargins -> 10], Background -> White, ItemSize -> Fit],
					TrackedSymbols :> {repo, branch}
				]
			}},
			Alignment -> {Left, Top},
			Background -> GrayLevel[0.95],
			Dividers -> {Center, Center},
			FrameStyle -> LightGray
		],
		SynchronousUpdating -> False,
		TrackedSymbols :> {repo}
	]
]


ShowRepoViewer[] := 
CreatePalette[
	RepoViewer[],
	Saveable -> False,
	WindowSize -> {650,500},
	WindowElements -> {"StatusArea", "HorizontalScrollBar", "VerticalScrollBar"},
	WindowFrameElements -> {"CloseBox", "ZoomBox", "MinimizeBox", "ResizeArea"},
	WindowTitle -> "Git"
]


(* ::Input:: *)
(*NotebookClose[nb];*)
(*nb = ShowRepoViewer[];*)


(* ::Subsection::Closed:: *)
(*Initialize the library*)


InitializeGitLibrary[]


(* ::Subsection::Closed:: *)
(*Package footer*)


End[];
EndPackage[];


(* ::Section:: *)
(*Tests*)


(* ::Subsection::Closed:: *)
(*Basic tests*)


(* ::Input:: *)
(*$GitLibraryInformation*)


(* ::Input:: *)
(*{GitRepoQ["/Users/jfultz/wolfram/fe/Fonts"],GitRepoQ["/Users/jfultz/wolfram/fe"],GitRepoQ["/files/git/fe/Fonts"]}*)


(* ::Input:: *)
(*repo=GitOpen["/Users/jfultz/test_repo"]*)


(* ::Input:: *)
(*GitProperties[repo]*)


(* ::Input:: *)
(*GitRange[repo,"feature/conflict"]*)


(* ::Input:: *)
(*GitCommit[ToGitObject[repo, "master"]]*)


(* ::Input:: *)
(*GitStatus[repo]*)


(* ::Input:: *)
(*GitSHA[repo,#]&/@{"master","master@{1}","ce36c95",Not["master"],"bogus","1234abcd",foo[bar],1/3}*)


(* ::Input:: *)
(*GitCommitQ[repo,#]&/@{"master","master@{1}","ce36c95",Not["master"],"bogus","1234abcd",foo[bar],1/3}*)


(* ::Input:: *)
(*{GitRemoteQ[repo,"origin"],GitRemoteQ[repo,"foo"]}*)


(* ::Input:: *)
(*{GitBranchQ[repo,"master"],GitBranchQ[repo,"foo"]}*)


(* ::Subsection::Closed:: *)
(*Fetch/Push/Branch tests*)


(* ::Input:: *)
(*repo2=GitOpen["/Users/jfultz/wolfram/git/Test2"]*)


(* ::Input:: *)
(*GitRemoteQ[repo2,"origin"]*)


(* ::Input:: *)
(*GitProperties[repo2]*)


(* ::Input:: *)
(*GitFetch[repo2,"origin"]*)


(* ::Input:: *)
(*GitPush[repo2,"origin","master"]*)


(* ::Input:: *)
(*GitCommitQ[repo2,"origin/master"]*)


(* ::Input:: *)
(*GitCreateBranch[repo2, "master", "origin/master"]*)


(* ::Input:: *)
(*GitCreateBranch[repo2, "master", "origin/master","Force"->True]*)


(* ::Input:: *)
(*GitSHA[repo2,"origin/master"]*)


(* ::Subsection::Closed:: *)
(*Git clone*)


(* ::Input:: *)
(*SetDirectory[$TemporaryDirectory];*)
(*cloneRepo1=GitClone["ssh://git@stash.wolfram.com:7999/misc/test_repo.git"]*)
(*ResetDirectory[];*)
(*GitRepoQ[FileNameJoin[{$TemporaryDirectory,"test_repo"}]]*)
(*GitProperties[cloneRepo1]["BareQ"]*)


(* ::Input:: *)
(*cloneRepo2 = GitClone[FileNameJoin[{$TemporaryDirectory,"test_repo"}],FileNameJoin[{$TemporaryDirectory,"test_repo2"}], "Bare"->True]*)
(*GitRepoQ[FileNameJoin[{$TemporaryDirectory,"test_repo2"}]]*)
(*GitProperties[cloneRepo2]["BareQ"]*)


(* ::Input:: *)
(*DeleteDirectory[FileNameJoin[{$TemporaryDirectory,"test_repo"}],DeleteContents->True];*)
(*DeleteDirectory[FileNameJoin[{$TemporaryDirectory,"test_repo2"}],DeleteContents->True];*)


(* ::Subsection::Closed:: *)
(*Git init*)


(* ::Input:: *)
(*SetDirectory[$TemporaryDirectory];*)
(*initRepo = GitInit["init_test"]*)
(*bareInitRepo = GitInit["nested/init_test_bare","Bare"->True]*)
(*GitProperties[#,"BareQ"]&/@{initRepo,bareInitRepo}==={False,True}*)
(*GitInit["init_test"]===$Failed*)
(*GitInit["init_test","Overwrite"->True]*)
(*ResetDirectory[]*)


(* ::Subsection::Closed:: *)
(*Git remote*)


(* ::Input:: *)
(*SetDirectory[$TemporaryDirectory];*)
(*cloneRepo1=GitClone["ssh://git@stash.wolfram.com:7999/misc/test_repo.git"]*)
(*ResetDirectory[];*)
(*GitProperties[cloneRepo1]["Remotes"]*)


(* ::Input:: *)
(*GitAddRemote[cloneRepo1,"new","ssh://git@stash.wolfram.com:7999/misc/test_repo.git"]*)
(*GitProperties[cloneRepo1]["Remotes"]*)
(*GitFetch[cloneRepo1,"new"]*)
(*GitProperties[cloneRepo1]["RemoteBranches"]*)
(*GitDeleteRemote[cloneRepo1,"new"]*)
(*GitProperties[cloneRepo1]["Remotes"]*)
(*GitProperties[cloneRepo1]["RemoteBranches"]*)


(* ::Input:: *)
(*DeleteDirectory[FileNameJoin[{$TemporaryDirectory,"test_repo"}],DeleteContents->True];*)


(* ::Subsection::Closed:: *)
(*Git merge*)


(* ::Input:: *)
(*Quiet@DeleteDirectory[FileNameJoin[{$TemporaryDirectory,"testrepo"}],DeleteContents->True];*)
(*SetDirectory[$TemporaryDirectory];*)
(*mergeRepo=GitClone["ssh://git@stash.wolfram.com:7999/~jfultz/testrepo.git"];*)
(*ResetDirectory[];*)


(* ::Input:: *)
(*commit=GitMerge[mergeRepo, {"origin/mergeA", "origin/mergeB"}, "master","CommitMessage"->"Merge mergeA and mergeB into HEAD"]*)


(* ::Input:: *)
(*Sort[GitProperties[commit]["Parents"]]===Sort[ToGitObject[mergerepo,#]&/@{"origin/mergeA","origin/mergeB","HEAD@{1}"}]*)


(* ::Input:: *)
(*GitProperties[ GitMerge[mergeRepo, {"origin/mergeA", "origin/mergeB"}, None]]["Parents"]===Sort[ToGitObject[mergerepo,#]&/@{"origin/mergeA","origin/mergeB"}]*)


(* ::Input:: *)
(*GitMerge[mergeRepo, {"origin/mergeA", "origin/mergeB"}, "AllowCommit"->False]*)


(* ::Input:: *)
(*GitMerge[mergeRepo, {"origin/mergeA", "origin/mergeB"}, "AllowCommit"->False,"AllowIndexChanges"->False]*)


(* ::Subsection::Closed:: *)
(*Git checkout*)


(* ::Input:: *)
(*Quiet@DeleteDirectory[FileNameJoin[{$TemporaryDirectory,"testrepo"}],DeleteContents->True];SetDirectory[$TemporaryDirectory];*)
(*repo=GitClone["ssh://git@stash.wolfram.com:7999/~jfultz/testrepo.git"];*)
(*ResetDirectory[];*)


(* ::Input:: *)
(*GitProperties[repo]["HEAD"]*)
(*GitProperties[repo]["RemoteBranches"]*)


(* ::Input:: *)
(*GitCheckoutReference[repo,"merge1"]*)
(*GitProperties[repo]["HEAD"]*)


(* ::Input:: *)
(*GitCheckoutReference[repo,GitSHA[repo,"origin/merge1"]]*)
(*GitProperties[repo]["HEAD"]*)


(* ::Input:: *)
(*GitCheckoutReference[repo,"origin/merge1"]*)
(*GitProperties[repo]["HEAD"]*)


(* ::Input:: *)
(*GitCheckoutReference[repo,"merge2","CheckoutStrategy"->{"Force"}]*)
(*GitProperties[repo]["HEAD"]*)


(* ::Input:: *)
(*DeleteDirectory[FileNameJoin[{$TemporaryDirectory,"testrepo"}],DeleteContents->True]*)


(* ::Subsection::Closed:: *)
(*Git signature*)


(* ::Input:: *)
(*GitSignature[]*)


(* ::Input:: *)
(*GitSignature[GitOpen["c:\\wolfram\\fe\\FrontEnd"]]*)


(* ::Input:: *)
(*GitSignature[GitOpen["c:\\wolfram\\fe\\FrontEnd"],"master"]*)


(* ::Subsection::Closed:: *)
(*Git trees, commits*)


(* ::Input:: *)
(*Quiet@DeleteDirectory[FileNameJoin[{$TemporaryDirectory,"testrepo"}],DeleteContents->True];SetDirectory[$TemporaryDirectory];*)
(*repo=GitClone["ssh://git@stash.wolfram.com:7999/~jfultz/testrepo.git"];*)
(*ResetDirectory[];*)


(* ::Input:: *)
(*Dataset[tree=GitExpandTree[GitProperties[ToGitObject[repo, "master"]]["Tree"]]]*)


(* ::Input:: *)
(*GitExpandTree[GitProperties[ToGitObject[repo, "master"]]["Tree"]]===GitExpandTree[ToGitObject[repo, "master"]]*)


(* ::Input:: *)
(*newsubtree=tree[[1;;3]];*)
(*newsubtreeobj=GitWriteTree[newsubtree]*)
(*Sort[newsubtree]===Sort[GitExpandTree[newsubtreeobj]]*)


(* ::Input:: *)
(*newtree=Prepend[tree[[4;;6]], <|"Object"->newsubtreeobj,"Name"->"fish","FileMode"->"Tree"|>];*)
(*newtreeobj=GitWriteTree[newtree]*)
(*Dataset[GitExpandTree[newtreeobj,1]]*)
(*Dataset[GitExpandTree[newtreeobj,Infinity]]*)


(* ::Input:: *)
(*sig=<|"Name"->"Michael Garibaldi","Email"->"garibaldi@b5.com","TimeStamp"->DateObject[List[2025,6,1],TimeObject[List[0,0,0.]],TimeZone->0.]|>;*)
(*GitCommit[repo,"Testing GitCommit",newtreeobj, "AuthorSignature"->GitProperties[ToGitObject[repo, "master"]]["Author"],*)
(*"CommitterSignature"->sig]*)
(*ToGitObject[repo, "HEAD"]===%*)
(*GitProperties[%%]["Author"]===GitProperties[ToGitObject[repo, "master~1"]]["Author"]*)
(*GitProperties[%%%]["Committer"]===sig*)
(*GitCreateBranch[repo, "myBranch", "origin/myBranch", "UpstreamBranch"->Automatic];*)
(*GitCommit[repo, "Testing branch commit", newtreeobj, "myBranch"]*)
(*ToGitObject[repo, "myBranch"] === %*)


(* ::Subsection::Closed:: *)
(*Lou tests*)


(* ::Input:: *)
(*repo = GitOpen["/files/git/fe/Fonts"]*)


(* ::Input:: *)
(*GitRemoteQ[repo, "origin"]*)


(* ::Input:: *)
(*GitStatus[repo]*)


(* ::Input:: *)
(*GitFetch[repo, "origin"]*)


(* ::Subsection::Closed:: *)
(*Cherry-pick tests*)


(* ::Input:: *)
(*ferepo=GitOpen["~/wolfram/fe/FrontEnd"]*)


(* ::Input:: *)
(*GitSHA[ferepo,"origin/bugfix/266779"]*)


(* ::Input:: *)
(*GitCherryPick[ferepo, "origin/bugfix/266779","origin/master","WOLFRAM_STASH_REBASE_HEAD"]*)


(* ::Input:: *)
(*GitCherryPick[ferepo, "origin/bugfix/266779","origin/master","refs/heads/WOLFRAM_STASH_REBASE_HEAD"]*)
