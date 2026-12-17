/*
 *  gitLink
 *
 *  Created by John Fultz on 6/18/14.
 *  Copyright (c) 2014 Wolfram Research. All rights reserved.
 *
 */

#include <stdlib.h>
#include <math.h>
#include <time.h>

#include "mathlink.h"
#include "WolframLibrary.h"
#include "git2.h"
#include "Signature.h"
#include "GitLinkRepository.h"
#include "GitLinkCommit.h"

#include "Message.h"
#include "MLHelper.h"
#include "RepoInterface.h"


/// Converts the date list of a DateObject to a git time. The date list is the wall-clock time in the
/// DateObject's own time zone, which is either numeric (the normalized form
/// DateObject[{y, m, d, h, min, s}, "Instant", "Gregorian", tz], or TimeZone -> tz), or else (for
/// a named time zone, which can't be resolved here) taken to be the local time zone.
static bool gitTimeFromDateObject(const MLExpr& dateExpr, git_time_t& time, int& offset)
{
	if (!dateExpr.testHead("DateObject") || dateExpr.length() < 1)
		return false;
	MLExpr dateList = dateExpr.part(1);
	int dateLength = dateList.isList() ? dateList.length() : 0;
	if (dateLength < 1)
		return false;

	struct tm fields = { 0, 0, 0, 1, 0, 0, 0, 0, -1};
	fields.tm_year = dateList.part(1).asInt() - 1900;
	if (dateLength >= 2)
		fields.tm_mon = dateList.part(2).asInt() - 1;
	if (dateLength >= 3)
		fields.tm_mday = dateList.part(3).asInt();
	if (dateLength >= 4)
	{
		fields.tm_hour = dateList.part(4).asInt();
		if (dateLength >= 5)
			fields.tm_min = dateList.part(5).asInt();
		if (dateLength >= 6)
			fields.tm_sec = (int) floor(dateList.part(6).asDouble()); // like UnixTime, drop fractions of a second
	}
	else if (dateExpr.length() >= 2 && dateExpr.part(2).testHead("TimeObject") && dateExpr.part(2).part(1).isList())
	{
		MLExpr timeList = dateExpr.part(2).part(1);
		if (timeList.length() >= 1)
			fields.tm_hour = timeList.part(1).asInt();
		if (timeList.length() >= 2)
			fields.tm_min = timeList.part(2).asInt();
		if (timeList.length() >= 3)
			fields.tm_sec = (int) floor(timeList.part(3).asDouble());
	}

	bool haveTimeZone = false;
	double timeZone = 0.;
	for (int i = 2; i <= dateExpr.length(); i++)
	{
		MLExpr arg = dateExpr.part(i);
		if (arg.isReal() || arg.isInteger())
		{
			timeZone = arg.asDouble();
			haveTimeZone = true;
			break;
		}
		if (arg.isRule() && arg.part(1).testSymbol("TimeZone"))
		{
			MLExpr zone = arg.part(2);
			if (zone.isReal() || zone.isInteger())
			{
				timeZone = zone.asDouble();
				haveTimeZone = true;
			}
			break;
		}
	}

	// The fields, read as UTC. timegm and mktime normalize their argument, so each gets a copy.
	struct tm utcFields = fields;
#if WIN
	time_t fieldsAsUTC = _mkgmtime(&utcFields);
#else
	time_t fieldsAsUTC = timegm(&utcFields);
#endif
	if (haveTimeZone)
	{
		time = (git_time_t) fieldsAsUTC - (git_time_t) llround(timeZone * 3600.);
		offset = (int) lround(timeZone * 60.);
	}
	else
	{
		struct tm localFields = fields;
		time_t localTime = mktime(&localFields);
		time = (git_time_t) localTime;
		offset = (int) ((fieldsAsUTC - localTime) / 60);
	}
	return true;
}

Signature::Signature()
{
	git_config* config = NULL;
	git_config* snapshot = NULL;
	const char* name = NULL;
	const char* email = NULL;

	// the strings returned by git_config_get_string live as long as the snapshot
	if (git_config_open_default(&config) == 0 && git_config_snapshot(&snapshot, config) == 0 &&
		git_config_get_string(&name, snapshot, "user.name") == 0 &&
		git_config_get_string(&email, snapshot, "user.email") == 0)
		git_signature_now(&sig_, name, email);
	git_config_free(snapshot);
	git_config_free(config);
}

Signature::Signature(const Signature& signature)
{
	if (signature.sig_)
		git_signature_dup(&sig_, signature.sig_);
}

Signature::Signature(const GitLinkRepository& repo)
{
	// git_signature_default crashes with a NULL repo
	if (repo.isValid())
		git_signature_default(&sig_, const_cast<git_repository*>(repo.repo()));
	if (sig_ == NULL)
		*this = Signature();
}

bool Signature::isDefaultSpec(const MLExpr& expr)
{
	return expr.isNull() || expr.testSymbol("Automatic") || expr.testSymbol("None") ||
		(expr.isList() && expr.length() == 0);
}

Signature::Signature(const GitLinkRepository& repo, const MLExpr& expr)
{
	if (isDefaultSpec(expr))
		*this = Signature(repo);
	else
		*this = Signature(expr);
}

/// Makes the signature given by expr, or leaves it invalid (NULL) if expr doesn't specify one: an
/// explicitly given signature is never replaced by the default identity. expr is either
/// - the argument list of GitSignature: {} (the default identity), {repo} (the identity configured for
///   repo), or {repo, commit} (the author of commit; {repo, commit, "Committer"} gives its committer),
/// - a GitRepo, for the identity configured for it, or
/// - an Association with string values for "Name" and "Email", and a DateObject for "TimeStamp"
///   (now if the key is missing, Automatic or None).
Signature::Signature(const MLExpr& expr)
{
	MLExpr e = expr;
	bool isArgumentList = false;

	if (e.isList())
	{
		if (e.length() == 0)
		{
			*this = Signature();
			return;
		}
		else if (expr.length() == 1)
		{
			e = e.part(1);
			isArgumentList = true;
		}
		else if (expr.length() >= 2)
		{
			GitLinkRepository repo(expr.part(1));
			GitLinkCommit commit(repo, expr.part(2));
			const git_commit* c = commit.commit();
			const git_signature* s;

			if (c == NULL)
				return;
			if (expr.length() >= 3 && expr.part(3).testString("Committer"))
				s = git_commit_committer(c);
			else
				s = git_commit_author(c);
			git_signature_dup(&sig_, s);
			return;
		}
	}
	if (e.testHead("Association"))
	{
		MLExpr nameExpr;
		MLExpr emailExpr;
		MLExpr timeExpr;

		for (int i = 1; i <= e.length(); i++)
		{
			if (!e.part(i).isRule())
				continue;
			MLExpr key = e.part(i).part(1);
			MLExpr value = e.part(i).part(2);
			if (key.testString("Name"))
				nameExpr = value;
			else if (key.testString("Email"))
				emailExpr = value;
			else if (key.testString("TimeStamp"))
				timeExpr = value;
		}

		// the strings live as long as nameExpr and emailExpr
		const char* name = nameExpr.isString() ? nameExpr.asString() : NULL;
		const char* email = emailExpr.isString() ? emailExpr.asString() : NULL;
		git_time_t timeStamp = 0;
		int offset = 0;
		bool useNow = timeExpr.isNull() || timeExpr.testSymbol("Automatic") || timeExpr.testSymbol("None");

		// git_signature_new rejects empty names and emails, and ones with angle brackets
		if (name && email)
		{
			if (useNow)
				git_signature_now(&sig_, name, email);
			else if (gitTimeFromDateObject(timeExpr, timeStamp, offset))
				git_signature_new(&sig_, name, email, timeStamp, offset);
		}
	}
	else if (e.testHead("GitRepo") || (isArgumentList && e.isString()))
	{
		GitLinkRepository repo(e);
		if (repo.isValid())
			*this = Signature(repo);
	}
}

Signature::Signature(const git_signature* signature)
{
	if (signature)
		git_signature_dup(&sig_, signature);
}

Signature& Signature::operator=(const Signature& signature)
{
	if (sig_)
		git_signature_free(sig_);
	sig_ = NULL;
	if (signature.sig_)
		git_signature_dup(&sig_, signature.sig_);
	return *this;
}

void Signature::writeAssociation(MLINK lnk) const
{
	MLHelper helper(lnk);
	writeAssociation(helper);
}

void Signature::writeAssociation(MLHelper& helper) const
{
	if (sig_)
	{
		helper.beginFunction("Association");
		helper.putRule("Name", sig_->name);
		helper.putRule("Email", sig_->email);
		helper.putRule("TimeStamp", sig_->when);
		helper.endFunction();
	}
	else
		helper.putSymbol("$Failed");
}
