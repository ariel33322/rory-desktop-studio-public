"""Local adapters. No network, shell, subprocess, credentials or transcript storage."""
import datetime as dt
import hashlib
import json
import math
import os
import re
from pathlib import Path

STATES = {"working", "testing", "approval", "done", "error", "idle", "exhausted", "offline"}
WINDOWS = ("session", "week")


def number(x, ceiling=10**15):
    if type(x) in (int, float) and 0 <= x <= ceiling and math.isfinite(x):
        return x
    return None


def label(s):
    return re.sub(r"[^\w .@+-]", "", s)[:64].strip() if isinstance(s, str) else ""


def ident(provider, value):
    return hashlib.sha256((provider+":"+str(value)).encode()).hexdigest()[:16]


def project(cwd):
    return label(Path(cwd).name) if isinstance(cwd,str) else ""


def stamp(value):
    if isinstance(value,str):
        try:
            return int(dt.datetime.fromisoformat(value.replace("Z","+00:00")).timestamp())
        except (OSError, ValueError, OverflowError):
            return 0
    return int((number(value) or 0) / (1000 if (number(value) or 0)>10**11 else 1))


def quota(used,reset,now):
    p=number(used,100)
    if p is None:
        return None
    return dict(used=p,remaining=round(100-p,3),reset=number(reset,4102444800),at=now)


def state(row,kind,at,estimate=False):
    if kind in STATES and at>=row.get("stateAt",0):
        row.update(state=kind,stateAt=at,estimated=estimate)
        if kind in ("done","error","idle","offline","exhausted"):
            row.pop("progress",None)


def hook(provider,data,now):
    """Only selected fields survive. Never return decisions to an agent."""
    sid=data.get("session_id")
    if not isinstance(sid,str) or not sid:
        return None
    row=dict(provider=provider,id=ident(provider,sid),at=now)
    if data.get("cwd"):
        row["project"]=project(data["cwd"])
    if isinstance(data.get("model"),str):
        row["model"]=label(data["model"])
    event=data.get("hook_event_name")
    kind={"SessionStart":"idle","UserPromptSubmit":"working","PermissionRequest":"approval",
          "PreToolUse":"working","PostToolUse":"working","PostToolUseFailure":"error",
          "Stop":"done","StopFailure":"error","SessionEnd":"offline"}.get(event)
    if event=="Notification" and data.get("notification_type")=="permission_prompt":
        kind="approval"
    if event=="StopFailure" and data.get("error")=="rate_limit":
        kind="exhausted"
    tool=data.get("tool_name")
    args=data.get("tool_input") or {}
    if event=="PreToolUse" and tool in ("Bash","shell","exec_command") and isinstance(args,dict):
        command=args.get("command",args.get("cmd",""))
        if isinstance(command,str) and re.search(r"(?:^|&&|;)\s*(?:\S*/)?(?:pytest|python3? -m (?:pytest|unittest)|(?:cargo|npm|go|pnpm|yarn|make) test|ctest|qmltestrunner|(?:sh |bash )?(?:\./)?tests/run-[\w.-]+)(?:\s|$)",command[:2048]):
            kind="testing"
            row["testSignal"]=True
    if tool=="update_plan" and isinstance(args,dict) and event=="PostToolUse":
        plan=args.get("plan")
        if isinstance(plan,list) and plan and all(isinstance(p,dict) and p.get("status") in ("pending","in_progress","completed") for p in plan):
            done=sum(p["status"]=="completed" for p in plan)
            row["progress"]=dict(done=done,total=len(plan),percent=round(100*done/len(plan),1))
    if kind:
        state(row,kind,now,kind=="testing")
        if event=="UserPromptSubmit":
            row["progress"]=None
        return row
    return None


def plan_event(data,now):
    if data.get("method")!="turn/plan/updated":
        return None
    params=data["params"]
    plan=[{"status":"in_progress" if p["status"]=="inProgress" else p["status"]} for p in params["plan"]]
    row=hook("codex",dict(hook_event_name="PostToolUse",session_id=params["threadId"],
                         tool_name="update_plan",tool_input=dict(plan=plan)),now)
    return row if row and "progress" in row else None


class Claude:
    key="claude"

    @staticmethod
    def statusline(data,now):
        sid=data.get("session_id")
        if not isinstance(sid,str) or not sid:
            return None
        row=dict(provider="claude",id=ident("claude",sid),at=now,metricsAt=now,
                 project=project((data.get("workspace") or {}).get("project_dir") or data.get("cwd")),
                 model=label((data.get("model") or {}).get("id")))
        window=data.get("context_window") or {}
        usage=window.get("current_usage") or {}
        row.update(input=number(window.get("total_input_tokens")),output=number(window.get("total_output_tokens")),
                   cached=number(usage.get("cache_read_input_tokens")),written=number(usage.get("cache_creation_input_tokens")),
                   context=number(window.get("used_percentage"),100),capacity=number(window.get("context_window_size")),
                   cost=number((data.get("cost") or {}).get("total_cost_usd")))
        for key,raw in zip(WINDOWS,("five_hour","seven_day")):
            q=(data.get("rate_limits") or {}).get(raw) or {}
            v=quota(q.get("used_percentage"),q.get("resets_at"),now)
            if v:
                row[key]=v
        return row

    def scan(self,home,rows,now):
        folder=home/".claude/sessions"
        for file in list(folder.glob("*.json"))[:96]:
            try:
                if file.is_symlink() or not file.is_file() or file.stat().st_size>65536:
                    continue
                data=json.loads(file.read_bytes())
                sid=data.get("sessionId")
                pid=data.get("pid")
                if not isinstance(sid,str) or type(pid)!=int or pid<=0:
                    continue
                uid=ident(self.key,sid)
                process=Path("/proc")/str(pid)
                if not process.exists() or process.stat().st_uid!=os.getuid():
                    continue
                if not (process/"comm").read_text().strip().startswith("claude"):
                    continue
                t=min(now,stamp(data.get("statusUpdatedAt") or data.get("updatedAt")) or int(file.stat().st_mtime))
                row=rows.setdefault(uid,dict(id=uid,provider=self.key))
                row.update(connected=True,project=project(data.get("cwd")),at=max(row.get("at",0),t))
                kind={"busy":"working","running":"working","working":"working",
                      "waiting_for_permission":"approval","idle":"idle","error":"error"}.get(data.get("status"))
                if kind and t>row.get("stateAt",0):
                    state(row,kind,t)
            except (OSError,ValueError,TypeError,AttributeError):
                continue


class Codex:
    key="codex"
    # Rollout envelopes are not a stable API. Ignore every response_item (including messages).
    header=re.compile(rb'^\{"timestamp":"([^"]+)","type":"(event_msg|turn_context|session_meta)","payload":\{')
    event=re.compile(rb'"type":"([a-z_]+)"')
    types={"task_started":"working","turn_started":"working","task_complete":"done",
           "turn_complete":"done","turn_aborted":"idle","error":"error","exec_approval_request":"approval",
           "apply_patch_approval_request":"approval","exec_command_begin":"working","exec_command_end":"working"}

    @staticmethod
    def field(raw,key):
        m=re.search(rb'"'+key+rb'":("(?:[^"\\]|\\.){1,1024}")',raw[:4096])
        return json.loads(m[1]) if m else None

    def consume(self,row,line,now):
        m=self.header.match(line[:210])
        if not m:
            return
        t=stamp(m[1].decode())
        if not t or t>now+60:
            return
        payload=line[m.end():m.end()+4096]
        if m[2] in (b"turn_context",b"session_meta"):
            cwd=self.field(payload,b"cwd")
            model=self.field(payload,b"model")
            if cwd:
                row["project"]=project(cwd)
            if model:
                row["model"]=label(model)
            return
        match=self.event.match(payload[:96])
        event=match[1].decode() if match else ""
        if event not in self.types and event!="token_count":
            return
        row["at"]=max(row.get("at",0),t)
        if event!="token_count":
            if event in ("task_started","turn_started") and t>=row.get("stateAt",0):
                row.pop("progress",None)
            if event=="error" and b'"usage_limit_exceeded"' in payload[:2048]:
                state(row,"exhausted",t)
            else:
                state(row,self.types[event],t)
            return
        data=json.loads(line)["payload"]
        info=data.get("info") or {}
        usage=info.get("total_token_usage") or {}
        last=info.get("last_token_usage") or {}
        if usage and t>=row.get("metricsAt",0):
            row.update(metricsAt=t,input=number(usage.get("input_tokens")),output=number(usage.get("output_tokens")),
                       total=number(usage.get("total_tokens")),cached=number(usage.get("cached_input_tokens")),
                       written=number(usage.get("cache_write_input_tokens")),capacity=number(info.get("model_context_window")))
            used=number(last.get("total_tokens"))
            row["context"]=round(100*used/row["capacity"],1) if row["capacity"] and used is not None else None
        limits=data.get("rate_limits") or {}
        if limits.get("limit_id") not in (None,"codex"):
            return
        for key in ("primary","secondary"):
            q=limits.get(key) or {}
            target={300:"session",10080:"week"}.get(q.get("window_minutes"))
            value=quota(q.get("used_percent"),q.get("resets_at"),t)
            if target and value and t>=row.get(target,{}).get("at",0):
                row[target]=value

    def scan(self,home,rows,now):
        folder=home/".codex/sessions"
        if not folder.is_dir():
            return
        candidates=[]
        for day in sorted(folder.glob("????/??/??"),reverse=True)[:14]:
            if not day.resolve().is_relative_to(folder.resolve()):
                continue
            for f in day.glob("rollout-*.jsonl"):
                try:
                    if not f.is_symlink() and f.is_file():
                        candidates.append((f.stat().st_mtime,f))
                except OSError:
                    pass
        for modified,file in sorted(candidates,reverse=True)[:24]:
            if modified<now-86400:
                continue
            try:
                self.read(file,rows,now)
            except (OSError,ValueError,TypeError,AttributeError):
                continue

    def read(self,file,rows,now):
        match=re.search(r"([a-fA-F0-9-]{36})\.jsonl$",file.name)
        if not match:
            return
        uid=ident(self.key,match[1])
        row=rows.setdefault(uid,dict(id=uid,provider=self.key))
        with file.open("rb") as stream:
            st=os.fstat(stream.fileno())
            offset=row.get("offset",0) if row.get("inode")==st.st_ino else 0
            if offset==st.st_size:
                row["connected"]=True
                return
            if offset>st.st_size:
                offset=0
            if offset==0 and st.st_size>1024*1024:
                self.consume(row,stream.readline(4096),now)
            start=max(offset,st.st_size-1024*1024)
            stream.seek(start)
            if start!=offset:
                stream.readline(1024*1024)
            while stream.tell()<st.st_size:
                pos=stream.tell()
                line=stream.readline(min(1024*1024,st.st_size-pos))
                if not line.endswith(b"\n"):
                    stream.seek(pos)
                    break
                try:
                    self.consume(row,line,now)
                except (ValueError,TypeError,AttributeError):
                    continue
            row.update(inode=st.st_ino,offset=stream.tell(),connected=True)


ADAPTERS={a.key:a for a in (Claude(),Codex())}
