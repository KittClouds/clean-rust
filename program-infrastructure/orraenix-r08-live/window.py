import ctypes as c,ctypes.wintypes as w,sys,time
u=c.windll.user32
pid=int(sys.argv[1])
for _ in range(120):
 found=[]
 @c.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
 def cb(h,l):
  p=w.DWORD();u.GetWindowThreadProcessId(h,c.byref(p))
  if p.value==pid and u.IsWindowVisible(h):
   t=c.create_unicode_buffer(200);u.GetWindowTextW(h,t,200)
   if t.value in ('ORR\u00c6NIX R01','ORR\u00c6NIX R08'):found.append(h)
  return True
 u.EnumWindows(cb,0)
 if len(found)==1:
  h=found[0]
  if sys.argv[2]=='close':
   assert u.PostMessageW(h,16,0,0)
  else:
   assert u.SetWindowTextW(h,'ORR\u00c6NIX R08')
   t=c.create_unicode_buffer(200);u.GetWindowTextW(h,t,200)
   assert t.value=='ORR\u00c6NIX R08'
   print(pid,h,ascii(t.value))
  break
 time.sleep(.25)
else:sys.exit(1)
