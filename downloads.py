"""Monitor incomplete files in the local XDG downloads directory, without polling at idle."""
import ctypes, json, os, select, struct, subprocess, time
from pathlib import Path

def watch(folder):
    lib = ctypes.CDLL(None,use_errno=True)
    fd=lib.inotify_init1(os.O_CLOEXEC|os.O_NONBLOCK)
    if fd<0 or lib.inotify_add_watch(fd,os.fsencode(folder),0x3c0|0x8|0xc00)<0:
        raise OSError(ctypes.get_errno(),"Cannot watch Downloads")
    def partial(name):
        return name.endswith(('.crdownload','.part','.download','.opdownload'))
    def info(name):
        try:
            path=folder/name
            if not path.is_symlink() and path.is_file():
                return path.stat()
        except OSError:
            pass
    def send(kind,name='',size=0,rate=0):
        print(json.dumps(dict(kind=kind,name=name[:160],size=size,rate=round(rate),count=len(active))),flush=True)
    active={}
    for path in folder.iterdir():
        if partial(path.name) and (st:=info(path.name)) and time.time()-st.st_mtime<60:
            active[path.name]=(st.st_size,time.monotonic())
    moves={}
    tick=time.monotonic()
    while True:
        if select.select([fd],[],[],max(0,tick-time.monotonic()) if active else None)[0]:
            data=os.read(fd,65536)
            i=0
            while i<len(data):
                _,mask,cookie,n=struct.unpack_from('iIII',data,i)
                name=os.fsdecode(data[i+16:i+16+n].split(b'\0')[0])
                i+=16+n
                if mask&0xc00: return
                if not name or mask&0x40000000: continue
                if mask&0x40 and partial(name):
                    moves[cookie]=name
                    if len(moves)>128: moves.pop(next(iter(moves)))
                if partial(name) and mask&0x188:
                    if name not in active and (st:=info(name)):
                        active[name]=(st.st_size,time.monotonic())
                        tick=time.monotonic()
                if partial(name) and mask&0x200:
                    active.pop(name,None)
                    if not active: send('idle')
                if mask&0x80 and cookie in moves:
                    active.pop(moves.pop(cookie),None)
                    if not partial(name) and not name.startswith('.') and (st:=info(name)):
                        send('done',name,st.st_size)
        now=time.monotonic()
        if active and now>=tick:
            total=speed=0
            for name,(before,then) in list(active.items()):
                st=info(name)
                if not st or time.time()-st.st_mtime>120:
                    del active[name]
                    continue
                total+=st.st_size
                speed+=max(0,st.st_size-before)/max(.2,now-then)
                active[name]=(st.st_size,now)
            if active: send('down',next(reversed(active)),total,speed)
            else: send('idle')
            tick=now+.8

if __name__=='__main__':
    folder=Path(subprocess.check_output(['xdg-user-dir','DOWNLOAD'],text=True).strip())
    if folder.is_absolute() and folder!=Path.home() and folder.is_dir():
        watch(folder)
