import concurrent.futures
import http.client
import json
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import patch
import app


class SchedulingTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.patch=patch.object(app,'DB_PATH',Path(self.temp.name)/'test.sqlite3');self.patch.start()
        app.initialize();app.seed()
        self.db=app.connect()
        self.base={'subject_id':2,'instructor_id':2,'room_id':2,'section_id':2,'days':['Tue','Thu'],'start':'13:00','end':'14:00','semester':'1st Semester','school_year':'2026-2027'}
    def tearDown(self):
        self.db.close();self.patch.stop();self.temp.cleanup()
    def save(self,**changes):return app.save_resource(self.db,'schedules',{**self.base,**changes})
    def test_conflict_free_persists(self):
        record=self.save();self.assertIsNotNone(self.db.execute('SELECT id FROM schedules WHERE id=?',(record,)).fetchone())
    def test_instructor_overlap(self):
        with self.assertRaises(app.Problem) as ctx:self.save(start='10:30',end='11:00',room_id=3,section_id=1)
        self.assertTrue(any('Instructor double-booking' in s for s in ctx.exception.details))
    def test_room_overlap(self):
        with self.assertRaises(app.Problem) as ctx:self.save(instructor_id=3,start='10:30',end='11:00',section_id=1)
        self.assertTrue(any('Room conflict' in s for s in ctx.exception.details))
    def test_section_overlap(self):
        with self.assertRaises(app.Problem) as ctx:self.save(instructor_id=3,room_id=3,start='10:30',end='11:00')
        self.assertTrue(any('Section class-time overlap' in s for s in ctx.exception.details))
    def test_duplicate(self):
        with self.assertRaises(app.Problem) as ctx:self.save(start='10:00',end='11:30')
        self.assertTrue(any('duplicate schedule' in s for s in ctx.exception.details))
    def test_adjacent_meetings_allowed(self):self.save(start='11:30',end='12:30')
    def test_separate_semester_allowed(self):self.save(start='10:00',end='11:30',semester='2nd Semester')
    def test_separate_year_allowed(self):self.save(start='10:00',end='11:30',school_year='2027-2028')
    def test_any_shared_day_conflicts(self):
        with self.assertRaises(app.Problem):self.save(start='10:15',end='11:00',days=['Tue'])
    def test_availability_days(self):
        with self.assertRaises(app.Problem) as ctx:self.save(days=['Mon'])
        self.assertIn('Class is outside instructor availability.',ctx.exception.details)
    def test_availability_hours(self):
        with self.assertRaises(app.Problem):self.save(start='16:00',end='18:00')
    def test_capacity_and_maintenance(self):
        with self.assertRaises(app.Problem) as ctx:self.save(room_id=4)
        self.assertTrue(any('capacity' in s for s in ctx.exception.details));self.assertTrue(any('maintenance' in s for s in ctx.exception.details))
    def test_invalid_inputs(self):
        for changes in [{'start':'9:00'},{'end':'01:00'},{'days':[]},{'days':['Monday']},{'school_year':'2026-2028'},{'semester':'foo'},{'room_id':True},{'room_id':1.5}]:
            with self.subTest(changes=changes),self.assertRaises(app.Problem):self.save(**changes)
    def test_missing_foreign_key(self):
        with self.assertRaises(app.Problem):self.save(room_id=999)
    def test_edit_excludes_self(self):
        r=dict(self.db.execute('SELECT * FROM schedules WHERE id=2').fetchone());r['days']=r['days'].split(',')
        app.save_resource(self.db,'schedules',r,2)
    def test_edit_rejects_conflict_and_rolls_back(self):
        record=self.save()
        with self.assertRaises(app.Problem):app.save_resource(self.db,'schedules',{**self.base,'start':'10:00','end':'11:00'},record)
        self.assertEqual(self.db.execute('SELECT start FROM schedules WHERE id=?',(record,)).fetchone()[0],'13:00')
    def test_resource_change_preserves_existing_schedules(self):
        r=dict(self.db.execute('SELECT * FROM rooms WHERE id=1').fetchone());r['capacity']=10
        with self.assertRaises(app.Problem):app.save_resource(self.db,'rooms',r,1)
        self.assertEqual(self.db.execute('SELECT capacity FROM rooms WHERE id=1').fetchone()[0],35)
    def test_instructor_availability_change_rejected(self):
        r=dict(self.db.execute('SELECT * FROM instructors WHERE id=1').fetchone());r['days']=['Tue']
        with self.assertRaises(app.Problem):app.save_resource(self.db,'instructors',r,1)
    def test_foreign_key_delete_guard(self):
        with self.assertRaises(app.sqlite3.IntegrityError):self.db.execute('DELETE FROM rooms WHERE id=1')
    def test_atomic_concurrent_saves(self):
        def write():
            with app.connect() as db:
                try:app.save_resource(db,'schedules',self.base);return True
                except app.Problem:return False
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:results=list(pool.map(lambda _:write(),range(2)))
        self.assertEqual(sorted(results),[False,True])
    def test_report_filters_and_escaping(self):
        self.assertEqual(len(app.report_data(self.db,{'section_id':['2']})),1)
        self.db.execute('UPDATE subjects SET name=? WHERE id=1',('<script>alert(1)</script>',));self.db.commit()
        output=app.report_html(self.db,{})
        self.assertNotIn(b'<script>alert',output);self.assertIn(b'&lt;script&gt;',output)
    def test_load_deduplicates_split_meetings(self):
        self.save(start='14:00',end='15:00')
        tables=app.report_tables(self.db,{'kind':['instructors']})
        maria=next(row for row in tables[0][2] if row[0]=='Maria Santos')
        self.assertEqual(maria[1],3)
    def test_pdf_all_reports(self):
        output=app.report_pdf(self.db,{'kind':['all']});self.assertTrue(output.startswith(b'%PDF-'));self.assertGreater(len(output),3000)
    def test_demo_has_no_conflicts(self):self.assertEqual(app.audit(self.db),[])


class HttpTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp=tempfile.TemporaryDirectory();cls.patch=patch.object(app,'DB_PATH',Path(cls.temp.name)/'http.sqlite3');cls.patch.start();app.initialize();app.seed()
        with app.connect() as db:
            for role in ['admin','scheduler','viewer']:
                db.execute('INSERT INTO users(username,password,role) VALUES(?,?,?)',(role,app.password_hash('Test password 123!'),role))
        cls.server=app.ThreadingHTTPServer(('127.0.0.1',0),app.Handler);cls.port=cls.server.server_address[1]
        cls.thread=threading.Thread(target=cls.server.serve_forever,daemon=True);cls.thread.start()
    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown();cls.server.server_close();cls.thread.join();cls.patch.stop();cls.temp.cleanup()
    def request(self,path,method='GET',body=None,cookie=None,csrf=None,origin=None):
        conn=http.client.HTTPConnection('127.0.0.1',self.port,timeout=10)
        headers={}
        if body is not None:headers['Content-Type']='application/json'
        if cookie:headers['Cookie']=cookie
        if csrf:headers['X-CSRF-Token']=csrf
        if origin:headers['Origin']=origin
        conn.request(method,path,body=json.dumps(body) if body is not None else None,headers=headers)
        response=conn.getresponse();payload=response.read();status=response.status;cookie=response.getheader('Set-Cookie');conn.close()
        try:payload=json.loads(payload)
        except ValueError:pass
        return status,payload,cookie
    def login(self,role='admin'):
        status,result,cookie=self.request('/api/login','POST',{'username':role,'password':'Test password 123!'})
        self.assertEqual(status,200);self.assertIn('HttpOnly',cookie);self.assertIn('SameSite=Strict',cookie)
        return cookie.split(';')[0],result['csrf']
    def test_unauthenticated_data_and_reports_blocked(self):
        for path in ['/api/state','/api/report','/api/session']:self.assertEqual(self.request(path)[0],401)
    def test_login_and_session(self):
        cookie,csrf=self.login();status,result,_=self.request('/api/session',cookie=cookie)
        self.assertEqual(status,200);self.assertEqual(result['csrf'],csrf);self.assertNotIn('password',result['user'])
    def test_bad_login(self):self.assertEqual(self.request('/api/login','POST',{'username':'nobody','password':'wrong'})[0],401)
    def test_csrf(self):
        cookie,_=self.login();self.assertEqual(self.request('/api/logout','POST',{},cookie=cookie)[0],403)
    def test_origin(self):self.assertEqual(self.request('/api/login','POST',{},origin='https://evil.example')[0],403)
    def test_viewer_cannot_write(self):
        cookie,csrf=self.login('viewer');self.assertEqual(self.request('/api/rooms','POST',{},cookie,csrf)[0],403)
    def test_scheduler_cannot_manage_resources(self):
        cookie,csrf=self.login('scheduler');self.assertEqual(self.request('/api/subjects','POST',{},cookie,csrf)[0],403)
    def test_scheduler_can_validate(self):
        cookie,csrf=self.login('scheduler');body={'subject_id':1,'instructor_id':1,'room_id':1,'section_id':1,'days':['Fri'],'start':'14:00','end':'15:00','semester':'1st Semester','school_year':'2026-2027'}
        status,result,_=self.request('/api/schedules/validate','POST',body,cookie,csrf);self.assertEqual(status,200);self.assertTrue(result['valid'])
    def test_logout_revokes(self):
        cookie,csrf=self.login();self.assertEqual(self.request('/api/logout','POST',{},cookie,csrf)[0],200);self.assertEqual(self.request('/api/state',cookie=cookie)[0],401)
    def test_state_and_reports(self):
        cookie,_=self.login('viewer');self.assertEqual(self.request('/api/state',cookie=cookie)[0],200)
        status,body,_=self.request('/api/report?kind=all&format=pdf',cookie=cookie);self.assertEqual(status,200);self.assertTrue(body.startswith(b'%PDF'))
    def test_password_change_invalidates_sessions(self):
        cookie,csrf=self.login('admin');new='New password 567!'
        self.assertEqual(self.request('/api/password','POST',{'current':'Test password 123!','password':new},cookie,csrf)[0],200)
        self.assertEqual(self.request('/api/session',cookie=cookie)[0],401)
        with app.connect() as db:db.execute('UPDATE users SET password=? WHERE username=?',(app.password_hash('Test password 123!'),'admin'))
    def test_role_creation_requires_admin(self):
        cookie,csrf=self.login('scheduler');self.assertEqual(self.request('/api/users','POST',{'username':'newuser','password':'New password 123!','role':'admin'},cookie,csrf)[0],403)
    def test_rate_limit(self):
        for _ in range(8):self.assertEqual(self.request('/api/login','POST',{'username':'rate-user','password':'wrong'})[0],401)
        self.assertEqual(self.request('/api/login','POST',{'username':'rate-user','password':'wrong'})[0],429)

if __name__=='__main__':unittest.main(verbosity=2)
