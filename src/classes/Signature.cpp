/*
 *  gitLink
 *
 *  Created by John Fultz on 6/18/14.
 *  Copyright (c) 2014 Wolfram Research. All rights reserved.
 *
 */

#include <stdlib.h>
#include <stdint.h>
#include <string.h>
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


/// The number of days from 1970-01-01 to a date of the proleptic Gregorian calendar (negative before it). The month
/// can be out of range (it is normalized), and so can the day. Unlike timegm (which Windows lacks) and _mkgmtime
/// (which fails before 1970), it works for any date. (H. Hinnant's days_from_civil, with years starting in March.)
static git_time_t daysFromCivil(git_time_t year, git_time_t month, git_time_t day)
{
	year += (month >= 1) ? (month - 1) / 12 : -((12 - month) / 12);
	month = ((month - 1) % 12 + 12) % 12 + 1;
	year -= (month <= 2);
	const git_time_t era = (year >= 0 ? year : year - 399) / 400;
	const git_time_t yearOfEra = year - era * 400;
	const git_time_t dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1;
	const git_time_t dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear;
	return era * 146097 + dayOfEra - 719468;
}

/// Converts the date list of a DateObject to a git time. The date list is the wall-clock time in the
/// DateObject's own time zone, which is either numeric (the normalized form
/// DateObject[{y, m, d, h, min, s}, "Instant", "Gregorian", tz], or TimeZone -> tz), or else (for
/// a named time zone, which can't be resolved here) taken to be the local time zone. Fails for times and offsets
/// which a commit can't store.
static bool gitTimeFromDateObject(const MLExpr& dateExpr, git_time_t& time, int& offset)
{
	if (!dateExpr.testHead("DateObject") || dateExpr.length() < 1)
		return false;
	MLExpr dateList = dateExpr.part(1);
	int dateLength = dateList.isList() ? dateList.length() : 0;
	if (dateLength < 1)
		return false;

	int year = dateList.part(1).asInt();
	int month = (dateLength >= 2) ? dateList.part(2).asInt() : 1;
	int day = (dateLength >= 3) ? dateList.part(3).asInt() : 1;
	int hour = 0, minute = 0, second = 0;
	if (dateLength >= 4)
	{
		hour = dateList.part(4).asInt();
		if (dateLength >= 5)
			minute = dateList.part(5).asInt();
		if (dateLength >= 6)
			second = (int) floor(dateList.part(6).asDouble()); // like UnixTime, drop fractions of a second
	}
	else if (dateExpr.length() >= 2 && dateExpr.part(2).testHead("TimeObject") && dateExpr.part(2).part(1).isList())
	{
		MLExpr timeList = dateExpr.part(2).part(1);
		if (timeList.length() >= 1)
			hour = timeList.part(1).asInt();
		if (timeList.length() >= 2)
			minute = timeList.part(2).asInt();
		if (timeList.length() >= 3)
			second = (int) floor(timeList.part(3).asDouble());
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

	// A commit stores the offset as +HHMM. Larger offsets make commits that git fsck rejects (badTimezone), and
	// libgit2 reads offsets of 15 hours or more back as +0000, so reject them, as well as infinite ones.
	if (haveTimeZone && !(isfinite(timeZone) && fabs(timeZone * 60.) < 14 * 60 + 59.5))
		return false;

	// the fields, read as UTC
	git_time_t fieldsAsUTC = daysFromCivil(year, month, day) * 86400 + (git_time_t) hour * 3600 + minute * 60 + second;
	if (haveTimeZone)
	{
		time = fieldsAsUTC - (git_time_t) llround(timeZone * 3600.);
		offset = (int) lround(timeZone * 60.);
	}
	else
	{
		// mktime fails for times it can't represent (e.g., any before 1970 on Windows), and then it leaves
		// tm_wday alone
		struct tm localFields;
		memset(&localFields, 0, sizeof(localFields));
		localFields.tm_year = year - 1900;
		localFields.tm_mon = month - 1;
		localFields.tm_mday = day;
		localFields.tm_hour = hour;
		localFields.tm_min = minute;
		localFields.tm_sec = second;
		localFields.tm_wday = -1;
		localFields.tm_isdst = -1;
		time_t localTime = mktime(&localFields);
		if (localTime == (time_t) -1 && localFields.tm_wday == -1)
			return false;
		time = (git_time_t) localTime;
		offset = (int) ((fieldsAsUTC - time) / 60);
	}

	// libgit2 writes the time of a signature as an unsigned 32-bit number
	return time >= 0 && time <= (git_time_t) UINT32_MAX;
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
