---------------------------- MODULE BreakTimer ----------------------------
(* A model of BreakTimer.handle(_:at:) in apps/app/Sources/EyeBreakCore/BreakTimer.swift.  *)
(* One TLA+ step is one call of handle, or one unit of time passing (Advance).     *)
(* The timer state is one record t, and Handle(t, e) mirrors handle(e) case by     *)
(* case, so a reviewer can read them side by side.                                *)
EXTENDS Integers, FiniteSets

CONSTANTS
  FocusChoices,        \* focusSeconds values updateSettings may pick
  SessionChoices,      \* sessionsPerLongBreak values updateSettings may pick
  ShortLen, LongLen,   \* shortBreakSeconds, longBreakSeconds
  CooldownChoices,     \* Rules.cooldownSeconds values
  SessionLimitChoices, \* Rules.postponesPerSession values, NoLimit for nil
  DayLimitChoices,     \* Rules.postponesPerDay values, NoLimit for nil
  SkipChoices,         \* subset of {"anytime", "after", "never"}
  SkipAfter,           \* the seconds of SkipRule.after
  PauseForChoices,     \* seconds of Event.pauseFor
  PostponeChoices,     \* seconds of Event.postpone
  AwayChoices,         \* awaySeconds of Event.returned
  MaxRem,              \* bound: a postpone that would push remaining past it is not explored
  MaxPostpones,        \* bound: a postpone that would push either count past it is not explored
  NoLimit              \* a model value for a nil limit

NoDl == -1

(* PauseReason, reduced by symmetry: asleep, away, offHours take the same branches as  *)
(* locked (not automatic, not user, not cooldown); the five other automatic reasons *)
(* take the same branches as meeting and video. Two automatic ones are kept so one  *)
(* can end while another stays.                                                     *)
Reasons == {"user", "locked", "meeting", "video", "cooldown"}
Automatic == {"meeting", "video"}
ShellReasons == Reasons \ {"cooldown"}
NoDeadlines == [r \in Reasons |-> NoDl]
MaxFocus == CHOOSE f \in FocusChoices : \A g \in FocusChoices : g <= f
Max(a, b) == IF a > b THEN a ELSE b
Min(a, b) == IF a < b THEN a ELSE b

VARIABLES
  t,          \* the BreakTimer value
  ev,         \* the last event handled, a ghost for the action properties
  autoEnded,  \* ghost: in this pause, the set of automatic reasons went from some to none, and stayed empty
  gToday,     \* ghost: postpones granted since the last calendar day change
  quiet       \* liveness only: from now on the outside world only lets time pass and ticks

vars == <<t, ev, autoEnded, gToday, quiet>>

(* States that differ only in the last event are one state; the action properties *)
(* still read the real event of each step. *)
View == <<t, autoEnded, gToday, quiet>>

Seconds(k) == IF k = "short" THEN ShortLen ELSE LongLen

Upcoming(s) ==
  IF s.phase = "onBreak" THEN s.kind
  ELSE IF s.done + 1 >= s.spl THEN "long" ELSE "short"

DlKeys(s) == {r \in Reasons : s.dl[r] # NoDl}

Today(s) == IF s.sameDay THEN s.pday ELSE 0

CanPostpone(s) ==
  /\ s.phase # "onBreak"
  /\ s.limS = NoLimit \/ s.psess < s.limS
  /\ s.limD = NoLimit \/ Today(s) < s.limD

CanSkip(s) ==
  /\ s.phase = "onBreak"
  /\ \/ s.skip = "anytime"
     \/ s.skip = "after" /\ s.age >= SkipAfter

Fresh(s) == [s EXCEPT !.phase = "focus", !.kind = "short", !.rem = s.focus, !.elapsed = 0, !.reasons = {}]

EndSession(s) ==
  [s EXCEPT !.done = IF Upcoming(s) = "long" THEN 0 ELSE Min(s.done + 1, s.spl - 1), !.psess = 0, !.age = 0]

EndAway(s, away) ==
  LET s1 == EndSession(s) IN IF away >= LongLen THEN [s1 EXCEPT !.done = 0] ELSE s1

BeginBreak(s, k) ==
  [s EXCEPT !.dl = NoDeadlines, !.age = 0, !.phase = "onBreak", !.kind = k,
            !.rem = Seconds(k), !.elapsed = 0, !.reasons = {}]

EndBreak(s) == Fresh(EndSession(s))

CountPostpone(s) ==
  [s EXCEPT !.pday = Today(s) + 1, !.sameDay = TRUE, !.psess = s.psess + 1]

Drop(s, r) == [s EXCEPT !.reasons = s.reasons \ {r}, !.dl[r] = NoDl]

PauseIn(s, r) ==
  CASE s.phase = "focus" -> [s EXCEPT !.phase = "paused", !.reasons = {r}]
    [] s.phase = "paused" ->
         LET s1 == IF r \in Automatic THEN Drop(s, "cooldown") ELSE s
             s2 == IF r = "user" THEN [s1 EXCEPT !.dl["user"] = NoDl] ELSE s1
         IN [s2 EXCEPT !.reasons = s2.reasons \cup {r}]

Pause(s, r) == IF s.phase = "onBreak" THEN PauseIn(EndBreak(s), r) ELSE PauseIn(s, r)

Resume(s, r) ==
  IF s.phase = "paused" /\ r \in s.reasons THEN
    LET s1 == Drop(s, r)
        s2 == IF r \in Automatic /\ s.cool > 0 /\ s1.reasons \cap Automatic = {}
              THEN [s1 EXCEPT !.reasons = s1.reasons \cup {"cooldown"}, !.dl["cooldown"] = s.cool]
              ELSE s1
    IN IF s2.reasons = {} THEN [s2 EXCEPT !.phase = "focus"] ELSE s2
  ELSE s

RECURSIVE ResumeEach(_, _)
ResumeEach(s, due) ==
  IF due = {} THEN s
  ELSE LET r == CHOOSE x \in due : TRUE IN ResumeEach(Resume(s, r), due \ {r})

CountsAsBreak(s, away) == s.away /\ away >= Seconds(Upcoming(s))

Apply(s, u) ==
  LET left == Max(0, u.focus - (IF s.phase = "onBreak" THEN 0 ELSE s.elapsed))
      s1 == [s EXCEPT !.focus = u.focus, !.spl = u.spl, !.done = Min(s.done, u.spl - 1), !.skip = u.skip, !.away = u.away,
                      !.cool = u.cool, !.limS = u.limS, !.limD = u.limD]
  IN IF s.phase = "onBreak" THEN s1 ELSE [s1 EXCEPT !.rem = left]

Handle(s, e) ==
  CASE e.name = "tick" ->
         CASE s.phase = "focus" /\ s.rem = 0 /\ s.hold = "free" -> BeginBreak(s, Upcoming(s))
           [] s.phase = "onBreak" /\ s.rem = 0 -> EndBreak(s)
           [] s.phase = "paused" -> ResumeEach(s, {r \in DlKeys(s) : s.dl[r] = 0})
           [] OTHER -> s
    [] e.name = "startBreak" -> IF s.phase = "onBreak" THEN s ELSE BeginBreak(s, Upcoming(s))
    [] e.name = "startLongBreak" -> IF s.phase = "onBreak" THEN s ELSE BeginBreak(s, "long")
    [] e.name = "restart" ->
         IF s.phase = "paused" THEN [s EXCEPT !.psess = 0, !.rem = s.focus, !.elapsed = 0]
         ELSE Fresh([s EXCEPT !.dl = NoDeadlines, !.age = 0, !.psess = 0])
    [] e.name = "scheduledBreak" -> IF s.phase # "focus" THEN s
         ELSE IF s.hold = "free" THEN BeginBreak(s, Upcoming(s)) ELSE [s EXCEPT !.rem = 0]
    [] e.name = "skipBreak" -> IF CanSkip(s) THEN EndBreak(s) ELSE s
    [] e.name = "postpone" ->
         IF ~CanPostpone(s) THEN s
         ELSE LET s1 == CountPostpone(s) IN [s1 EXCEPT !.rem = s.rem + e.n]
    [] e.name = "pause" -> Pause(s, e.r)
    [] e.name = "pauseFor" -> LET s1 == Pause(s, "user") IN [s1 EXCEPT !.dl["user"] = e.n]
    [] e.name = "resume" -> Resume(s, e.r)
    [] e.name = "returned" ->
         IF ~CountsAsBreak(s, e.n) THEN s
         ELSE CASE s.phase = "focus" -> Fresh(EndAway(s, e.n))
                [] s.phase = "paused" -> [EndAway(s, e.n) EXCEPT !.rem = s.focus, !.elapsed = 0]
                [] OTHER -> s
    [] e.name = "updateSettings" -> Apply(s, e.u)
    [] e.name = "hold" -> [s EXCEPT !.hold = "held"]
    [] e.name = "release" -> IF s.hold = "held" THEN [s EXCEPT !.hold = "grace"] ELSE s

RuleChoices ==
  [skip : SkipChoices, away : BOOLEAN, cool : CooldownChoices, limS : SessionLimitChoices, limD : DayLimitChoices]

(* updateSettings may change the lengths; the rules stay as Init picked them. *)
SettingsChoices(s) ==
  {[focus |-> f, spl |-> n, skip |-> s.skip, away |-> s.away, cool |-> s.cool, limS |-> s.limS, limD |-> s.limD] :
     f \in FocusChoices, n \in SessionChoices}

Events ==
  {[name |-> n] : n \in {"tick", "startBreak", "startLongBreak", "restart", "scheduledBreak", "skipBreak", "hold", "release"}}
  \cup {[name |-> "postpone", n |-> x] : x \in PostponeChoices}
  \cup {[name |-> "pause", r |-> x] : x \in ShellReasons}
  \cup {[name |-> "pauseFor", n |-> x] : x \in PauseForChoices}
  \cup {[name |-> "resume", r |-> x] : x \in Reasons}
  \cup {[name |-> "returned", n |-> x] : x \in AwayChoices}
  \cup {[name |-> "updateSettings", u |-> x] : x \in SettingsChoices(t)}

Init ==
  /\ \E u \in RuleChoices :
       t = [phase |-> "focus", kind |-> "short", rem |-> MaxFocus, elapsed |-> 0, done |-> 0,
            reasons |-> {}, dl |-> NoDeadlines, age |-> 0, psess |-> 0, pday |-> 0, sameDay |-> FALSE, hold |-> "free",
            focus |-> MaxFocus, spl |-> CHOOSE x \in SessionChoices : \A y \in SessionChoices : x >= y,
            skip |-> u.skip, away |-> u.away, cool |-> u.cool, limS |-> u.limS, limD |-> u.limD]
  /\ ev = [name |-> "init"]
  /\ autoEnded = FALSE
  /\ gToday = 0
  /\ quiet = FALSE

AutoGhost(s, s2) ==
  IF s2.phase # "paused" \/ s2.reasons \cap Automatic # {} THEN FALSE
  ELSE IF s.phase = "paused" /\ s.reasons \cap Automatic # {} THEN TRUE
  ELSE autoEnded

Step(e) ==
  /\ LET s2 == Handle(t, e) IN
       /\ s2.rem <= MaxRem
       /\ s2.psess <= MaxPostpones /\ s2.pday <= MaxPostpones
       /\ t' = s2
       /\ autoEnded' = AutoGhost(t, s2)
       /\ gToday' = IF s2.psess > t.psess THEN gToday + 1 ELSE gToday
  /\ ev' = IF e.name = "updateSettings" THEN [name |-> e.name] ELSE e

Event == ~quiet /\ \E e \in Events : Step(e) /\ UNCHANGED quiet

Tick == Step([name |-> "tick"]) /\ UNCHANGED quiet

(* One unit of time passes. Focus counts down and focus time counts up, a break   *)
(* counts down, and a paused timer counts its deadlines down. Ticks come on time: *)
(* remaining stops at 0 instead of going late. Focus time stops at the largest     *)
(* focusSeconds, which is exact for updateSettings, its only reader. The grace     *)
(* period after a hold lasts one unit.                                             *)
Advance ==
  /\ t' = [t EXCEPT
       !.rem = IF t.phase = "paused" THEN t.rem ELSE Max(0, t.rem - 1),
       !.elapsed = IF t.phase = "focus" THEN Min(t.elapsed + 1, MaxFocus) ELSE t.elapsed,
       !.hold = IF t.hold = "grace" THEN "free" ELSE t.hold,
       !.age = IF t.phase = "onBreak" THEN Min(t.age + 1, SkipAfter) ELSE t.age,
       !.dl = [r \in Reasons |-> IF t.dl[r] = NoDl THEN NoDl ELSE Max(0, t.dl[r] - 1)]]
  /\ ev' = [name |-> "advance"]
  /\ UNCHANGED <<autoEnded, gToday, quiet>>

NewDay ==
  /\ ~quiet
  /\ t' = [t EXCEPT !.sameDay = FALSE]
  /\ gToday' = 0
  /\ ev' = [name |-> "newDay"]
  /\ UNCHANGED <<autoEnded, quiet>>

GoQuiet == ~quiet /\ quiet' = TRUE /\ ev' = [name |-> "quiet"] /\ UNCHANGED <<t, autoEnded, gToday>>

Next == Event \/ Tick \/ Advance \/ NewDay

Spec == Init /\ [][Next]_vars

LiveSpec == Init /\ [][Next \/ GoQuiet]_vars /\ WF_vars(Tick) /\ WF_vars(Advance)

-----------------------------------------------------------------------------
(* Invariants *)

PausedIffReasons == (t.phase = "paused") <=> (t.reasons # {})

DeadlinesAreReasons == DlKeys(t) \subseteq t.reasons

CooldownOnlyAfterAuto ==
  "cooldown" \in t.reasons =>
    /\ autoEnded
    /\ t.reasons \cap Automatic = {}
    /\ t.dl["cooldown"] # NoDl

SessionsBelowLimit == t.done < t.spl

NoBreakWhilePaused == t.phase = "onBreak" => t.reasons = {} /\ DlKeys(t) = {}

RemainingNonNegative == t.rem >= 0

(* Action properties *)

UserPauseEndsOnlyByUser ==
  [][ ("user" \in t.reasons /\ "user" \notin t'.reasons) =>
        \/ ev' = [name |-> "resume", r |-> "user"]
        \/ ev'.name = "tick" /\ t.dl["user"] = 0
        \/ ev'.name \in {"startBreak", "startLongBreak"} ]_vars

PostponeWithinLimits ==
  [][ t'.psess > t.psess =>
        /\ ev'.name = "postpone"
        /\ t.phase # "onBreak"
        /\ t.limS = NoLimit \/ t.psess < t.limS
        /\ t.limD = NoLimit \/ gToday < t.limD ]_vars

SkipFollowsRule ==
  [][ (ev'.name = "skipBreak" /\ t.phase = "onBreak" /\ t'.phase # "onBreak") =>
        \/ t.skip = "anytime"
        \/ t.skip = "after" /\ t.age >= SkipAfter ]_vars

AwayCountsOnlyWhenLongEnough ==
  [][ (ev'.name = "returned" /\ t' # t) =>
        /\ t.away
        /\ t.phase # "onBreak"
        /\ ev'.n >= Seconds(Upcoming(t)) ]_vars

NoUnaskedBreakWhileHeld ==
  [][ (t.phase # "onBreak" /\ t'.phase = "onBreak" /\ t.hold # "free") =>
        ev'.name \in {"startBreak", "startLongBreak"} ]_vars

(* Liveness: once nothing holds it and nothing else happens, a break starts. *)
ReleasedBreakStarts ==
  [](quiet /\ t.phase = "focus" /\ t.hold # "held" => <>(t.phase = "onBreak"))

(* Liveness: once only timed reasons hold the pause and nothing else happens, *)
(* the timer runs again.                                                       *)
TimedPauseEnds ==
  [](quiet /\ t.phase = "paused" /\ t.reasons \subseteq DlKeys(t) => <>(t.phase # "paused"))

=============================================================================
