"""T4C: single-origin JSON API, SQLite persistence and printable/PDF reports.
Run: python server/app.py --init-admin; python server/app.py
"""
import argparse
import getpass
import hashlib
import hmac
import html
import io
import json
import os
from pathlib import Path
import re
import secrets
import sqlite3
import time
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse
import mimetypes

ROOT = Path(__file__).resolve().parents[1]
DB_PATH = Path(os.environ.get('T4C_DB', str(ROOT / 'data/t4c.sqlite3')))
ORIGIN = os.environ.get('T4C_ORIGIN', 'http://localhost:8080').rstrip('/')
SECURE = ORIGIN.startswith('https://')
DAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
TABLES = {
    'rooms': ['name', 'capacity', 'location', 'status'],
    'subjects': ['code', 'name', 'units', 'department', 'description'],
    'instructors': ['name', 'department', 'days', 'start', 'end'],
    'sections': ['name', 'grade', 'students'],
    'schedules': ['subject_id', 'instructor_id', 'room_id', 'section_id', 'days', 'start', 'end', 'semester', 'school_year'],
}

class Problem(Exception):
    def __init__(self, message, status=400, details=None):
        self.message, self.status, self.details = message, status, details or []


def connect():
    db = sqlite3.connect(DB_PATH, timeout=15)
    db.row_factory = sqlite3.Row
    db.execute('PRAGMA foreign_keys = ON')
    return db


def initialize():
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    with connect() as db:
        db.executescript('''
        PRAGMA journal_mode=WAL;
        CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY, username TEXT UNIQUE COLLATE NOCASE NOT NULL, password TEXT NOT NULL, role TEXT NOT NULL CHECK(role IN ('admin','scheduler','viewer')));
        CREATE TABLE IF NOT EXISTS sessions(token TEXT PRIMARY KEY, user_id INTEGER REFERENCES users(id) ON DELETE CASCADE, csrf TEXT NOT NULL, expires INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS attempts(key TEXT PRIMARY KEY, count INTEGER NOT NULL, expires INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS rooms(id INTEGER PRIMARY KEY, name TEXT UNIQUE COLLATE NOCASE NOT NULL, capacity INTEGER NOT NULL CHECK(capacity>0), location TEXT NOT NULL, status TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS subjects(id INTEGER PRIMARY KEY, code TEXT UNIQUE COLLATE NOCASE NOT NULL, name TEXT NOT NULL, units INTEGER NOT NULL CHECK(units>0), department TEXT NOT NULL, description TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS instructors(id INTEGER PRIMARY KEY, name TEXT NOT NULL, department TEXT NOT NULL, days TEXT NOT NULL, start TEXT NOT NULL, end TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS sections(id INTEGER PRIMARY KEY, name TEXT UNIQUE COLLATE NOCASE NOT NULL, grade TEXT NOT NULL, students INTEGER NOT NULL CHECK(students>0));
        CREATE TABLE IF NOT EXISTS schedules(id INTEGER PRIMARY KEY, subject_id INTEGER NOT NULL REFERENCES subjects(id), instructor_id INTEGER NOT NULL REFERENCES instructors(id), room_id INTEGER NOT NULL REFERENCES rooms(id), section_id INTEGER NOT NULL REFERENCES sections(id), days TEXT NOT NULL, start TEXT NOT NULL, end TEXT NOT NULL, semester TEXT NOT NULL, school_year TEXT NOT NULL);
        CREATE INDEX IF NOT EXISTS schedules_term ON schedules(school_year,semester);
        ''')
    try:
        DB_PATH.chmod(0o600)
    except OSError:
        pass


def password_hash(password):
    salt = secrets.token_hex(16)
    value = hashlib.pbkdf2_hmac('sha256', password.encode(), salt.encode(), 600000).hex()
    return f'{salt}${value}'


def password_ok(password, stored):
    salt, value = stored.split('$')
    return hmac.compare_digest(hashlib.pbkdf2_hmac('sha256', password.encode(), salt.encode(), 600000).hex(), value)


def validate_password(value):
    if not isinstance(value, str) or not 12 <= len(value) <= 256:
        raise Problem('Use a password with 12–256 characters.')


def rows(db, table):
    return [dict(r) for r in db.execute(f'SELECT * FROM {table} ORDER BY id')]


def clean(table, body):
    result = {}
    for key in TABLES[table]:
        value = body.get(key, '' if key == 'description' else None)
        if key in ('capacity', 'units', 'students') or key.endswith('_id'):
            if isinstance(value, bool) or not re.fullmatch(r'[0-9]+', str(value)):
                raise Problem(f'{key.replace("_", " ")} must be a positive whole number.')
            value = int(value)
            if not 1 <= value <= 100000:
                raise Problem(f'{key} must be between 1 and 100000.')
        elif key == 'days':
            if not isinstance(value, list) or not value or any(d not in DAYS for d in value):
                raise Problem('Choose at least one valid day.')
            value = ','.join(d for d in DAYS if d in value)
        else:
            if not isinstance(value, str) or (not value.strip() and key != 'description') or len(value) > 1000:
                raise Problem(f'Enter a valid {key.replace("_", " ")} (up to 1000 characters).')
            value = value.strip()
        result[key] = value
    if 'start' in result:
        for key in ('start', 'end'):
            if not re.fullmatch(r'(?:[01][0-9]|2[0-3]):[0-5][0-9]', result[key]):
                raise Problem('Times must use HH:MM, for example 08:30.')
        if result['start'] >= result['end']:
            raise Problem('End time must be after start time; overnight classes are not supported.')
    if table == 'rooms' and result['status'] not in ('Available', 'Maintenance'):
        raise Problem('Room status must be Available or Maintenance. In Use is calculated.')
    if table == 'schedules':
        if result['semester'] not in ('1st Semester', '2nd Semester', 'Summer'):
            raise Problem('Choose a valid semester.')
        if not re.fullmatch(r'20\d{2}-20\d{2}', result['school_year']) or int(result['school_year'][5:]) != int(result['school_year'][:4]) + 1:
            raise Problem('School year must be consecutive, for example 2026-2027.')
    return result


def conflicts(db, data, exclude=None):
    found = []
    refs = {}
    for key, table in [('subject_id','subjects'),('instructor_id','instructors'),('room_id','rooms'),('section_id','sections')]:
        ref = db.execute(f'SELECT * FROM {table} WHERE id=?', (data[key],)).fetchone()
        if ref is None:
            raise Problem('A selected resource no longer exists. Refresh and choose again.')
        refs[table] = dict(ref)
    room, teacher, section = refs['rooms'], refs['instructors'], refs['sections']
    if room['status'] == 'Maintenance':
        found.append('Room is under maintenance.')
    if section['students'] > room['capacity']:
        found.append(f"Room capacity is {room['capacity']}; section has {section['students']} students.")
    if not set(data['days'].split(',')).issubset(teacher['days'].split(',')) or data['start'] < teacher['start'] or data['end'] > teacher['end']:
        found.append('Class is outside instructor availability.')
    for row in db.execute('SELECT * FROM schedules WHERE school_year=? AND semester=?', (data['school_year'], data['semester'])):
        if row['id'] == exclude:
            continue
        if not set(data['days'].split(',')) & set(row['days'].split(',')):
            continue
        if not (data['start'] < row['end'] and row['start'] < data['end']):
            continue
        prefix = f"Schedule #{row['id']} ({row['days']} {row['start']}–{row['end']})"
        if all(data[k] == row[k] for k in TABLES['schedules']):
            found.append(f'{prefix}: duplicate schedule.')
        for key, label in [('instructor_id','Instructor double-booking'),('room_id','Room conflict'),('section_id','Section class-time overlap')]:
            if data[key] == row[key]:
                found.append(f'{prefix}: {label}.')
    return found


def audit(db):
    return [{'id':r['id'], 'issues':conflicts(db, dict(r), r['id'])} for r in db.execute('SELECT * FROM schedules') if conflicts(db, dict(r), r['id'])]


def save_resource(db, table, body, record_id=None):
    data = clean(table, body)
    db.execute('BEGIN IMMEDIATE')  # serialize check + write, including concurrent requests
    try:
        if record_id is not None and not db.execute(f'SELECT id FROM {table} WHERE id=?',(record_id,)).fetchone():
            raise Problem('Record not found.', 404)
        if table == 'schedules':
            issues = conflicts(db, data, record_id)
            if issues:
                raise Problem('Conflict detected. Nothing was saved.', 409, issues)
        if record_id is None:
            keys = ','.join(data)
            marks = ','.join('?' for _ in data)
            record_id = db.execute(f'INSERT INTO {table} ({keys}) VALUES ({marks})', tuple(data.values())).lastrowid
        else:
            assignments = ','.join(f'{k}=?' for k in data)
            db.execute(f'UPDATE {table} SET {assignments} WHERE id=?', (*data.values(),record_id))
        if table in ('rooms','instructors','sections'):
            issues = audit(db)
            if issues:
                raise Problem('This change would invalidate existing schedules. Adjust those schedules first.',409,[f"Schedule #{r['id']}: {'; '.join(r['issues'])}" for r in issues])
        db.commit()
        return record_id
    except Exception:
        db.rollback()
        raise


def report_data(db, query):
    data = [dict(r) for r in db.execute('''SELECT s.*, u.name subject, u.code, u.units, i.name instructor, r.name room, c.name section, c.students FROM schedules s JOIN subjects u ON u.id=s.subject_id JOIN instructors i ON i.id=s.instructor_id JOIN rooms r ON r.id=s.room_id JOIN sections c ON c.id=s.section_id ORDER BY s.school_year,s.semester,s.start,s.id''')]
    for key in ('school_year','semester','instructor_id','room_id','section_id'):
        value = query.get(key, [''])[0]
        if value:
            data = [r for r in data if str(r[key]) == value]
    return data


def hours(row):
    def minutes(value):
        h,m = map(int,value.split(':')); return h*60+m
    return (minutes(row['end'])-minutes(row['start'])) / 60 * len(row['days'].split(','))


def report_summary(db, query):
    data = report_data(db, query)
    units = {}
    sections = {}
    events = {}
    for r in data:
        units[(r['instructor_id'],r['subject_id'],r['section_id'],r['school_year'],r['semester'])] = r['units']
        sections[r['section_id']] = r['students']
        for day in r['days'].split(','):
            key = (r['school_year'],r['semester'],day)
            events.setdefault(key, []).extend([(r['start'],1),(r['end'],-1)])
    peak = 0
    peak_at = 'No scheduled classes'
    for (year,term,day), values in events.items():
        active = 0
        # End events come first at equal times: adjacent classes never overlap.
        for stamp, delta in sorted(values):
            active += delta
            if active > peak:
                peak = active
                peak_at = f'{day} {stamp}, {term} {year} ({active} simultaneous classes)'
    teachers = len({r['instructor_id'] for r in data})
    return [f'Classes: {len(data)} | Instructors: {teachers} | Assigned rooms: {len({r["room_id"] for r in data})} | Sections: {len(sections)}',
            f'Assigned units: {sum(units.values())} | Average instructor load: {sum(units.values()) / max(1,teachers):.1f} units | Enrolled students: {sum(sections.values())}',
            f'Weekly hours (sum of selected terms): {sum(hours(r) for r in data):.1f} | Weekly time blocks: {sum(len(r["days"].split(",")) for r in data)}',
            'Peak usage: ' + peak_at]


def report_tables(db, query):
    data = report_data(db, query)
    kind = query.get('kind',['classes'])[0]
    if kind not in ('classes','instructors','rooms','sections','all'):
        raise Problem('Unknown report type.')
    tables = []
    if kind in ('classes','sections','all'):
        ordered = sorted(data, key=lambda r:(r['section'],r['start'])) if kind == 'sections' else data
        tables.append(('Section Schedule' if kind == 'sections' else 'Class Schedule', ['Subject','Instructor','Room','Section','Days','Time','Term'], [[r['code']+' '+r['subject'],r['instructor'],r['room'],r['section'],r['days'],r['start']+'–'+r['end'],r['semester']+' '+r['school_year']] for r in ordered]))
    if kind in ('instructors','all'):
        grouped = {}
        # A subject assigned to a section counts once per term, even if split into meetings.
        for r in data:
            g = grouped.setdefault(r['instructor_id'], {'name':r['instructor'],'units':{},'hours':0})
            g['units'][(r['subject_id'],r['section_id'],r['school_year'],r['semester'])] = r['units']
            g['hours'] += hours(r)
        tables.append(('Instructor Load',['Instructor','Assigned units','Weekly hours (sum of selected terms)'],[[g['name'],sum(g['units'].values()),f"{g['hours']:.1f}"] for g in grouped.values()]))
    if kind in ('rooms','all'):
        result=[]
        for room in rows(db,'rooms'):
            room_filter=query.get('room_id',[''])[0]
            if room_filter and str(room['id']) != room_filter: continue
            assigned=[r for r in data if r['room_id']==room['id']]
            terms=set((r['school_year'],r['semester']) for r in assigned)
            total=sum(hours(r) for r in assigned)
            # Fixed documented denominator: seven 24-hour days per selected active term.
            utilization=total/(168*max(1,len(terms)))*100
            result.append([room['name'],room['capacity'],room['status'],f'{total:.1f}',f'{utilization:.1f}%'])
        tables.append(('Room Utilization — 168 hours/week per active term',['Room','Capacity','Status','Weekly hours (sum)','Utilization'],result))
    if kind == 'all':
        tables.append(('Section Schedule',['Section','Subject','Instructor','Days','Time','Room'],[[r['section'],r['subject'],r['instructor'],r['days'],r['start']+'–'+r['end'],r['room']] for r in sorted(data,key=lambda r:(r['section'],r['start']))]))
    return tables


def report_html(db, query):
    esc=lambda s:html.escape(str(s))
    tables=report_tables(db,query)
    body=''.join('<section><h2>'+esc(title)+'</h2><table><thead><tr>'+''.join('<th>'+esc(c)+'</th>' for c in cols)+'</tr></thead><tbody>'+(''.join('<tr>'+''.join('<td>'+esc(c)+'</td>' for c in row)+'</tr>' for row in data) or '<tr><td colspan="8">No schedules match these filters.</td></tr>')+'</tbody></table></section>' for title,cols,data in tables)
    filters=' · '.join(f'{k}: {v[0]}' for k,v in query.items() if k not in ('format','kind')) or 'All academic periods'
    return ('<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>T4C System — Report</title><style>body{font:14px system-ui;margin:32px;color:#182b39}h1{color:#116c67}table{border-collapse:collapse;width:100%}th,td{padding:10px;text-align:left;border-bottom:1px solid #ddd}th{background:#edf5f3}section{margin-top:32px;overflow:auto}button{padding:12px;background:#116c67;color:white;border:0;border-radius:8px}@media print{button{display:none}body{margin:0;font-size:10px}section{break-before:page;overflow:visible}section:first-of-type{break-before:auto}thead{display:table-header-group}tr{break-inside:avoid}@page{size:A4 landscape;margin:12mm}</style><h1>T4C System</h1><p>Time for Class System · '+esc(filters)+'</p>'+''.join('<p>'+esc(item)+'</p>' for item in report_summary(db,query))+'<button id="print">Print / Save as PDF</button>'+body+'<script src="/report-print.js"></script></html>').encode()


def report_pdf(db, query):
    try:
        from reportlab.platypus import SimpleDocTemplate, Table, TableStyle, Paragraph, Spacer, PageBreak
        from reportlab.lib import colors
        from reportlab.lib.pagesizes import A4, landscape
        from reportlab.lib.styles import getSampleStyleSheet
    except ImportError:
        raise Problem('Install server/requirements.txt for PDF exports. Browser printing remains available.',503)
    stream=io.BytesIO(); styles=getSampleStyleSheet(); story=[]
    for idx,(title,cols,data) in enumerate(report_tables(db,query)):
        if idx: story.append(PageBreak())
        story += [Paragraph('T4C System — '+html.escape(title),styles['Heading1']),Paragraph(html.escape(' · '.join(f'{k}: {v[0]}' for k,v in query.items() if k not in ('format','kind')) or 'All academic periods'),styles['Normal']),Spacer(1,14)]
        if idx == 0:
            story += [Paragraph(html.escape(item),styles['Normal']) for item in report_summary(db,query)] + [Spacer(1,14)]
        matrix=[[Paragraph(html.escape(str(c)),styles['Normal']) for c in row] for row in [cols]+(data or [['No matching schedules']+['']*(len(cols)-1)])]
        table=Table(matrix,repeatRows=1,colWidths=[770/len(cols)]*len(cols))
        table.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#e4f1ed')),('VALIGN',(0,0),(-1,-1),'TOP'),('BOTTOMPADDING',(0,0),(-1,-1),9),('LINEBELOW',(0,0),(-1,-1),0.4,colors.lightgrey)]))
        story.append(table)
    SimpleDocTemplate(stream,pagesize=landscape(A4),rightMargin=35,leftMargin=35,topMargin=30,bottomMargin=30).build(story)
    return stream.getvalue()


class Handler(BaseHTTPRequestHandler):
    server_version='T4C'
    def log_message(self, fmt, *args):
        # Avoid query strings/session-sensitive data in logs.
        pass

    def reply(self, status, payload, content_type='application/json', cookie=None):
        if isinstance(payload,(dict,list)):
            payload=json.dumps(payload).encode()
        if isinstance(payload,str): payload=payload.encode()
        self.send_response(status)
        self.send_header('Content-Type',content_type)
        self.send_header('Content-Length',str(len(payload)))
        self.send_header('Cache-Control','no-store')
        self.send_header('X-Content-Type-Options','nosniff')
        self.send_header('X-Frame-Options','DENY')
        self.send_header('Referrer-Policy','same-origin')
        if cookie: self.send_header('Set-Cookie',cookie)
        if self.headers.get('Origin') == ORIGIN:
            self.send_header('Access-Control-Allow-Origin',ORIGIN)
            self.send_header('Access-Control-Allow-Credentials','true')
            self.send_header('Vary','Origin')
        self.end_headers(); self.wfile.write(payload)

    def body(self):
        if not self.headers.get('Content-Type','').startswith('application/json'):
            raise Problem('JSON request required.',415)
        try: size=int(self.headers.get('Content-Length','0'))
        except ValueError: raise Problem('Invalid request length.')
        if not 0 < size <= 65536: raise Problem('Request too large or empty.',413)
        try: value=json.loads(self.rfile.read(size))
        except (ValueError,UnicodeDecodeError): raise Problem('Malformed JSON.')
        if not isinstance(value,dict): raise Problem('JSON object required.')
        return value

    def session(self,db):
        cookie=SimpleCookie()
        try: cookie.load(self.headers.get('Cookie',''))
        except Exception: raise Problem('Sign in to continue.',401)
        token=cookie['t4c_session'].value if 't4c_session' in cookie else ''
        hashed=hashlib.sha256(token.encode()).hexdigest()
        row=db.execute('SELECT u.id,u.username,u.role,s.csrf FROM sessions s JOIN users u ON u.id=s.user_id WHERE s.token=? AND s.expires>?',(hashed,int(time.time()))).fetchone()
        if not row: raise Problem('Sign in to continue.',401)
        return dict(row),hashed

    def cookie(self,token,max_age=28800):
        return f't4c_session={token}; Path=/; HttpOnly; SameSite=Strict; Max-Age={max_age}'+('; Secure' if SECURE else '')

    def dispatch(self):
        parsed=urlparse(self.path); path=parsed.path; query=parse_qs(parsed.query)
        with connect() as db:
            if self.command == 'OPTIONS':
                if self.headers.get('Origin') != ORIGIN: raise Problem('Origin not allowed.',403)
                self.send_response(204)
                for key,value in [('Access-Control-Allow-Origin',ORIGIN),('Access-Control-Allow-Credentials','true'),('Access-Control-Allow-Methods','GET, POST, PUT, DELETE, OPTIONS'),('Access-Control-Allow-Headers','Content-Type, X-CSRF-Token'),('Vary','Origin')]: self.send_header(key,value)
                self.end_headers(); return
            if self.command != 'GET' and self.headers.get('Origin') not in (None,ORIGIN):
                raise Problem('Origin not allowed.',403)
            if path == '/api/login' and self.command == 'POST':
                body=self.body(); username=body.get('username',''); password=body.get('password','')
                if not isinstance(username,str) or not isinstance(password,str) or len(username)>100 or len(password)>256: raise Problem('Invalid credentials.',401)
                now=int(time.time()); key=hashlib.sha256((self.client_address[0]+username.lower()).encode()).hexdigest()
                db.execute('BEGIN IMMEDIATE')
                attempt=db.execute('SELECT * FROM attempts WHERE key=?',(key,)).fetchone()
                if attempt and attempt['expires']>now and attempt['count']>=8: raise Problem('Too many attempts. Try again in 15 minutes.',429)
                user=db.execute('SELECT * FROM users WHERE username=?',(username,)).fetchone()
                # Fixed dummy hash cost for nonexistent usernames.
                stored=user['password'] if user else '0'*32+'$'+'0'*64
                if not password_ok(password,stored):
                    count=attempt['count']+1 if attempt and attempt['expires']>now else 1
                    expires=attempt['expires'] if attempt and attempt['expires']>now else now+900
                    db.execute('INSERT OR REPLACE INTO attempts VALUES (?,?,?)',(key,count,expires)); db.commit()
                    raise Problem('Incorrect username or password.',401)
                db.execute('DELETE FROM attempts WHERE key=?',(key,))
                db.execute('DELETE FROM sessions WHERE expires<=?',(now,))
                token=secrets.token_urlsafe(32); csrf=secrets.token_urlsafe(32)
                db.execute('INSERT INTO sessions VALUES (?,?,?,?)',(hashlib.sha256(token.encode()).hexdigest(),user['id'],csrf,now+28800)); db.commit()
                self.reply(200,{'user':{'id':user['id'],'username':user['username'],'role':user['role']},'csrf':csrf},cookie=self.cookie(token)); return
            if path.startswith('/api/'):
                user,token=self.session(db)
                if self.command != 'GET' and not hmac.compare_digest(self.headers.get('X-CSRF-Token',''),user['csrf']): raise Problem('Session verification failed. Reload and try again.',403)
                if path == '/api/session' and self.command == 'GET':
                    self.reply(200,{'user':{k:user[k] for k in ('id','username','role')},'csrf':user['csrf']}); return
                if path == '/api/logout' and self.command == 'POST':
                    db.execute('DELETE FROM sessions WHERE token=?',(token,)); db.commit(); self.reply(200,{'ok':True},cookie=self.cookie('',0)); return
                if path == '/api/password' and self.command == 'POST':
                    body=self.body(); old=body.get('current',''); new=body.get('password',''); validate_password(new)
                    stored=db.execute('SELECT password FROM users WHERE id=?',(user['id'],)).fetchone()[0]
                    if not isinstance(old,str) or len(old)>256 or not password_ok(old,stored): raise Problem('Current password is incorrect.',403)
                    db.execute('UPDATE users SET password=? WHERE id=?',(password_hash(new),user['id'])); db.execute('DELETE FROM sessions WHERE user_id=?',(user['id'],)); db.commit()
                    self.reply(200,{'ok':True},cookie=self.cookie('',0)); return
                if path == '/api/state' and self.command == 'GET':
                    self.reply(200,{**{t:rows(db,t) for t in TABLES},'conflicts':audit(db)}); return
                if path == '/api/report' and self.command == 'GET':
                    pdf=query.get('format',[''])[0]=='pdf'
                    self.reply(200,report_pdf(db,query) if pdf else report_html(db,query),'application/pdf' if pdf else 'text/html; charset=utf-8'); return
                if path == '/api/users' and self.command == 'POST':
                    if user['role']!='admin': raise Problem('Administrator access required.',403)
                    body=self.body(); username=body.get('username',''); role=body.get('role','viewer'); password=body.get('password',''); validate_password(password)
                    if not isinstance(username,str) or not re.fullmatch(r'[A-Za-z0-9_.-]{3,50}',username) or role not in ('admin','scheduler','viewer'): raise Problem('Enter a valid username and role.')
                    db.execute('INSERT INTO users(username,password,role) VALUES(?,?,?)',(username,password_hash(password),role)); db.commit(); self.reply(201,{'ok':True}); return
                match=re.fullmatch(r'/api/(rooms|subjects|instructors|sections|schedules)(?:/(\d+|validate))?',path)
                if not match: raise Problem('Not found.',404)
                table,record=match.groups()
                if user['role']=='viewer' or (table!='schedules' and user['role']!='admin'): raise Problem('Your role does not permit this action.',403)
                if record=='validate' and table=='schedules' and self.command=='POST':
                    body=self.body(); exclude=body.get('id'); issues=conflicts(db,clean(table,body),exclude)
                    self.reply(200,{'valid':not issues,'conflicts':issues}); return
                record_id=int(record) if record and record.isdigit() else None
                if self.command in ('POST','PUT') and record!='validate':
                    if (self.command=='PUT') != (record_id is not None): raise Problem('Invalid resource URL.',400)
                    record_id=save_resource(db,table,self.body(),record_id)
                    self.reply(201 if self.command=='POST' else 200,{'id':record_id}); return
                if self.command=='DELETE' and record_id is not None:
                    count=db.execute(f'DELETE FROM {table} WHERE id=?',(record_id,)).rowcount; db.commit()
                    if not count: raise Problem('Record not found.',404)
                    self.reply(200,{'ok':True}); return
                raise Problem('Method not allowed.',405)
            if self.command!='GET': raise Problem('Not found.',404)
            if path=='/report-print.js':
                self.reply(200,"document.getElementById('print').addEventListener('click',()=>window.print());",'text/javascript'); return
            web=ROOT/'build/web'; target=(web/('index.html' if path=='/' else path.lstrip('/'))).resolve()
            if not target.is_relative_to(web.resolve()): raise Problem('Not found.',404)
            if target.is_file():
                mime=mimetypes.guess_type(str(target))[0] or 'application/octet-stream'
                self.reply(200,target.read_bytes(),mime); return
            self.reply(404,'Flutter web build is missing. Run flutter pub get, then flutter build web --no-web-resources-cdn.','text/plain')

    def handle_request(self):
        try: self.dispatch()
        except Problem as e: self.reply(e.status,{'error':e.message,'details':e.details})
        except sqlite3.IntegrityError: self.reply(409,{'error':'This record already exists or is referenced by a schedule. Remove assignments before deleting it.'})
        except (BrokenPipeError,ConnectionResetError): pass
        except Exception as e:
            print(f'Request failed: {type(e).__name__}',flush=True)
            self.reply(500,{'error':'Server could not complete the request.'})
    do_GET=do_POST=do_PUT=do_DELETE=do_OPTIONS=handle_request


def seed():
    with connect() as db:
        if any(db.execute(f'SELECT 1 FROM {t} LIMIT 1').fetchone() for t in TABLES):
            raise SystemExit('Demo data requires an empty academic database.')
        db.executemany('INSERT INTO rooms(name,capacity,location,status) VALUES(?,?,?,?)',[('Lab 1',35,'Building A · Floor 1','Available'),('Lab 2',30,'Building A · Floor 1','Available'),('Room 204',45,'Building B · Floor 2','Available'),('Seminar Room',20,'Building C · Floor 2','Maintenance')])
        db.executemany('INSERT INTO subjects(code,name,units,department,description) VALUES(?,?,?,?,?)',[('CS 101','Programming 1',3,'Computer Science','Programming fundamentals'),('CS 201','Database Management',3,'Computer Science','Relational database design'),('MATH 101','Discrete Mathematics',3,'Mathematics','Logic and discrete structures'),('IT 101','Web Development',3,'Information Technology','Web fundamentals')])
        db.executemany('INSERT INTO instructors(name,department,days,start,end) VALUES(?,?,?,?,?)',[('Juan Dela Cruz','Computer Science','Mon,Wed,Fri','08:00','17:00'),('Maria Santos','Information Systems','Tue,Thu','08:00','17:00'),('Pedro Reyes','Mathematics','Mon,Tue,Wed,Thu,Fri','08:00','17:00'),('Ana Lim','Information Technology','Mon,Tue,Wed,Thu,Fri','08:00','17:00')])
        db.executemany('INSERT INTO sections(name,grade,students) VALUES(?,?,?)',[('ICT 12-A','Grade 12',30),('ICT 12-B','Grade 12',25)])
        db.executemany('INSERT INTO schedules(subject_id,instructor_id,room_id,section_id,days,start,end,semester,school_year) VALUES(?,?,?,?,?,?,?,?,?)',[(1,1,1,1,'Mon,Wed,Fri','08:00','09:00','1st Semester','2026-2027'),(2,2,2,2,'Tue,Thu','10:00','11:30','1st Semester','2026-2027'),(3,3,3,1,'Tue,Thu','08:00','09:30','1st Semester','2026-2027'),(4,4,1,1,'Mon,Wed,Fri','09:00','10:00','1st Semester','2026-2027')])


if __name__=='__main__':
    parser=argparse.ArgumentParser(); parser.add_argument('--init-admin',action='store_true'); parser.add_argument('--seed-demo',action='store_true'); parser.add_argument('--port',type=int,default=8080); parser.add_argument('--host',default='127.0.0.1'); args=parser.parse_args()
    initialize()
    if args.init_admin:
        username=input('Admin username: ').strip(); password=getpass.getpass('Password (12+ characters): ')
        validate_password(password)
        if not re.fullmatch(r'[A-Za-z0-9_.-]{3,50}',username): raise SystemExit('Use 3–50 letters, digits, _, . or -.')
        if password != getpass.getpass('Confirm password: '): raise SystemExit('Passwords do not match.')
        with connect() as db: db.execute('INSERT INTO users(username,password,role) VALUES(?,?,?)',(username,password_hash(password),'admin'))
        print('Administrator created.'); raise SystemExit(0)
    if args.seed_demo: seed(); print('Demo academic records added.'); raise SystemExit(0)
    print(f'T4C System listening on {args.host}:{args.port}; allowed origin {ORIGIN}')
    ThreadingHTTPServer((args.host,args.port),Handler).serve_forever()
