#ifndef RepoStatus_h
#define RepoStatus_h

#include <deque>
#include <map>
#include <set>
#include <string>

typedef std::map<std::string, int> FileStatusMap;
class FileNameSet : public std::set<std::string>
{
public:
	std::deque<std::string> getPathSpecMatches(const PathString& spec);
};

class RepoStatus : public GitLinkSuperClass
{
public:
	/// recurseIgnoredDirs lists the files in ignored directories, rather than the directories (only matters if
	/// includeIgnored is true). A pathspec limits the status to the paths it matches.
	RepoStatus(GitLinkRepository& repo, bool doRenames, bool includeIgnored = false, bool recurseUntrackedDirs = false,
		bool recurseIgnoredDirs = false, const char* pathspec = NULL);

	bool isValid() { return isValid_; };
	void updateStatus();
	void writeStatus(MLINK lnk) const;
	/// whether checking out filePath could overwrite changes in the index or the working tree: filePath, a file
	/// at one of its parent directories, or anything in a directory at filePath has changes, or something exists
	/// at filePath in an untracked directory
	bool fileChanged(const std::string& filePath);
	/// Fails (leaving the file names partly converted) if a name can't be converted, e.g., if the user aborted.
	bool convertFileNamesToLower(WolframLibraryData libData);
	FileNameSet allFileNames();

private:
	bool isValid_;
	bool doRenames_;
	bool includeIgnored_;
	bool recurseUntrackedDirs_;
	bool recurseIgnoredDirs_;
	bool hasPathspec_;
	std::string pathspec_;
	GitLinkRepository& repo_;
	FileStatusMap indexStatus_;
	FileStatusMap workingTreeStatus_;


	void writeFiles_(MLHelper& helper, const char* keyName, git_status_t status) const;
	bool untrackedPathExists_(const std::string& filePath, size_t untrackedDirLength) const;

	static int statusCallback_(const char* path, unsigned int status_flags, void* payload);
};

#endif // RepoStatus_h
