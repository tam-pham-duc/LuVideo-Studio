#!/usr/bin/env python3
"""Build the native x64 Windows launcher from freestanding C using GNU tools.
No external compiler download required. Assembles PE32+ headers, Win32 import table,
RT_ICON/RT_GROUP_ICON, RT_VERSION, RT_MANIFEST and a relocation block.
Run in a Linux environment with gcc, GNU binutils and Python 3.
"""
from pathlib import Path
from datetime import datetime,timezone,timedelta
import json,struct,subprocess,hashlib,sys,re
ROOT=Path(__file__).resolve().parent.parent; BUILD=ROOT/'build'; OUT=ROOT.parent/'LuVideo-Studio-v2.1.0.exe'
BASE=0x140000000; SA=0x1000; FA=0x200
def p(fmt,*args):return struct.pack('<'+fmt,*args)
def align(x,a):return (x+a-1)//a*a
def pad(b,a):return b+b'\0'*(align(len(b),a)-len(b))
def run(*args):return subprocess.check_output(args,cwd=ROOT,text=True)
now=datetime.now(timezone.utc); ict=now.astimezone(timezone(timedelta(hours=7)))
info={'product':'LuVideo Studio','version':'2.1.0','author':'Lucas Pham','channel':'Portable · Windows x64','build_utc':now.strftime('%Y-%m-%d %H:%M:%S UTC'),'build_ict':ict.strftime('%Y-%m-%d %H:%M:%S'),'authenticode':'Unsigned','build_compiler':run('gcc','-dumpfullversion').strip(),'build_linker':run('ld','--version').splitlines()[0],'ui_runtime':'PowerShell 7 + WPF'}
(ROOT/'BuildInfo.json').write_text(json.dumps(info,ensure_ascii=False,indent=2),encoding='utf-8')
assets={'app':'LuVideoStudio.ps1','main':'MainWindow.xaml','folder':'FolderPicker.xaml','about':'About.xaml','icon':'AppIcon.ico','png':'AppIcon.png','info':'BuildInfo.json','demo':'Demo.json','boot':'Bootstrap.ps1','updates':'Updates.ps1','updateui':'UpdateCenter.xaml','updatehelper':'UpdateHelper.ps1'}
dlls={'KERNEL32.dll':['GetTempPathW','GetTempFileNameW','DeleteFileW','CreateDirectoryW','RemoveDirectoryW','CreateFileW','WriteFile','CloseHandle','GetEnvironmentVariableW','GetFileAttributesW','SearchPathW','CreateProcessW','WaitForSingleObject','GetExitCodeProcess','ExitProcess','GetCommandLineW','GetModuleFileNameW','GetCurrentProcessId','SetEnvironmentVariableW'],'USER32.dll':['MessageBoxW']}
asm=['.section .rodata,"a"']
for id,name in assets.items():
 asm.extend([f'.global asset_{id}, asset_{id}_end',f'asset_{id}:',f'.incbin "{name}"',f'asset_{id}_end:'])
asm+=['.section .idata,"aw"','.balign 8']
for dll,names in dlls.items():
 for n in names:asm.extend([f'.global iat_{n}',f'iat_{n}: .quad 0'])
 asm+=['.quad 0']
asm+=['.section .note.GNU-stack,"",@progbits']
(BUILD/'payload.S').write_text('\n'.join(asm)+'\n')
run('gcc','-c','-m64','-mabi=ms','-mno-red-zone','-fshort-wchar','-ffreestanding','-fno-builtin','-fno-stack-protector','-fno-asynchronous-unwind-tables','-fno-unwind-tables','-fno-ident','-fno-tree-loop-distribute-patterns','-fno-jump-tables','-fpie','-O2','-Wall','-Wextra','build/launcher.c','-o','build/launcher.o')
run('gcc','-c','build/payload.S','-o','build/payload.o')
run('ld','-T','build/link.ld','--no-undefined','-o','build/launcher.elf','build/launcher.o','build/payload.o')
symbols={}
for line in run('nm','-n','build/launcher.elf').splitlines():
 parts=line.split()
 if len(parts)==3:symbols[parts[2]]=int(parts[0],16)
sections=[]
for line in run('objdump','-h','build/launcher.elf').splitlines():
 m=re.match(r'\s*\d+\s+(\.\S+)\s+([0-9a-f]+)\s+([0-9a-f]+)\s+',line)
 if not m:continue
 name,size,addr=m[1],int(m[2],16),int(m[3],16)
 if name not in ('.text','.rdata','.data','.bss','.idata'):continue
 if name=='.bss':raw=b''
 else:
  output=BUILD/(name[1:]+'.bin')
  run('objcopy','--dump-section',f'{name}={output}','build/launcher.elf')
  raw=output.read_bytes();assert len(raw)==size
 sections.append({'name':name,'rva':addr-BASE,'size':size,'raw':raw})
idata=next(s for s in sections if s['name']=='.idata')
ib=bytearray(idata['raw']); irva=idata['rva']
def put_blob(blob,alignment=1):
 while len(ib)%alignment:ib.append(0)
 location=len(ib);ib.extend(blob);return irva+location
descs=[]
iat_rva=irva; iat_size=len(ib)
for dll,names in dlls.items():
 nameRVA=put_blob(dll.encode()+b'\0')
 thunks=[]
 for name in names:thunks.append(put_blob(p('H',0)+name.encode()+b'\0',2))
 for name,thunk in zip(names,thunks):
  off=symbols['iat_'+name]-BASE-irva
  struct.pack_into('<Q',ib,off,thunk)
 ilt=put_blob(b''.join(p('Q',v) for v in thunks+[0]),8)
 first=symbols['iat_'+names[0]]-BASE
 descs.append(p('IIIII',ilt,0,0,nameRVA,first))
import_rva=put_blob(b''.join(descs)+b'\0'*20,4);import_size=20*(len(descs)+1)
idata['raw']=bytes(ib);idata['size']=len(ib)
# Version resource: Microsoft VS_VERSION_INFO with UTF-16 string tables.
def wide(s):return (s+'\0').encode('utf-16le')
def block(key,value=b'',value_len=None,kind=0,children=()):
 b=pad(p('HHH',0,len(value) if value_len is None else value_len,kind)+wide(key),4)+value
 for child in children:b=pad(b,4)+child
 return p('H',len(b))+b[2:]
def string(key,value):return block(key,wide(value),len(value)+1,1)
pairs={'CompanyName':'Lucas Pham','FileDescription':'LuVideo Studio - Universal Video Downloader','FileVersion':'2.1.0.0','InternalName':'LuVideoStudio','LegalCopyright':'© 2026 Lucas Pham','OriginalFilename':'LuVideo-Studio-v2.1.0.exe','ProductName':'LuVideo Studio','ProductVersion':'2.1.0','Comments':f"Created by Lucas Pham | Build {info['build_ict']} ICT (UTC+7) | Portable Windows x64"}
table=block('040904B0',kind=1,children=[string(k,v) for k,v in pairs.items()])
sfi=block('StringFileInfo',kind=1,children=[table])
vfi=block('VarFileInfo',kind=1,children=[block('Translation',p('HH',0x409,1200))])
fixed=p('13I',0xFEEF04BD,0x10000,0x00020001,0,0x00020001,0,0x3f,0,0x40004,1,0,0,0)
version=block('VS_VERSION_INFO',fixed,children=[sfi,vfi])
# ICO file: individual images + one group icon resource.
ico=(ROOT/'AppIcon.ico').read_bytes()
reserved,typ,num=struct.unpack_from('<HHH',ico,0);assert (reserved,typ)==(0,1)
icons={};group=p('HHH',0,1,num)
for i in range(num):
 w,h,colors,res,planes,bitcount,size,offset=struct.unpack_from('<BBBBHHII',ico,6+i*16)
 icons[i+1]={1033:ico[offset:offset+size]}
 group+=p('BBBBHHIH',w,h,colors,res,planes,bitcount,size,i+1)
manifest=b'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
<assemblyIdentity version="2.1.0.0" processorArchitecture="amd64" name="LucasPham.LuVideoStudio" type="win32"/>
<description>LuVideo Studio</description>
<trustInfo xmlns="urn:schemas-microsoft-com:asm.v3"><security><requestedPrivileges><requestedExecutionLevel level="asInvoker" uiAccess="false"/></requestedPrivileges></security></trustInfo>
<compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1"><application><supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/></application></compatibility>
</assembly>'''
tree={3:icons,14:{101:{1033:group}},16:{1:{1033:version}},24:{1:{1033:manifest}}}
resource_rva=align(idata['rva']+idata['size'],SA)
rb=bytearray()
def alloc(n,a=4):
 while len(rb)%a:rb.append(0)
 off=len(rb);rb.extend(b'\0'*n);return off
def directory(tree):
 offset=alloc(16+8*len(tree));struct.pack_into('<IIHHHH',rb,offset,0,0,0,0,0,len(tree))
 for i,(name,child) in enumerate(sorted(tree.items())):
  if isinstance(child,dict):target=directory(child)|0x80000000
  else:
   entry=alloc(16);data=alloc(len(child));rb[data:data+len(child)]=child
   struct.pack_into('<IIII',rb,entry,resource_rva+data,len(child),0,0);target=entry
  struct.pack_into('<II',rb,offset+16+i*8,name,target)
 return offset
assert directory(tree)==0
sections.append({'name':'.rsrc','rva':resource_rva,'size':len(rb),'raw':bytes(rb)})
# Dummy 64-bit relocation in .data enables ASLR. All code/data references are RIP-relative.
data=next(s for s in sections if s['name']=='.data')
assert data['raw'][:8]==p('Q',BASE)
reloc=p('IIHH',data['rva']&~0xfff,12,0xA000|(data['rva']&0xfff),0)
reloc_rva=align(resource_rva+len(rb),SA)
sections.append({'name':'.reloc','rva':reloc_rva,'size':len(reloc),'raw':reloc})
# Build PE32+ file. Every section has its own virtual address and data characteristics.
sections.sort(key=lambda s:s['rva'])
chars={'.text':0x60000020,'.rdata':0x40000040,'.data':0xC0000040,'.bss':0xC0000080,'.idata':0xC0000040,'.rsrc':0x40000040,'.reloc':0x42000040}
DOS=bytearray(128);DOS[:2]=b'MZ';struct.pack_into('<I',DOS,0x3c,128)
DOS[64:104]=b'This program requires Microsoft Windows.'[:40]
header_size=align(128+4+20+240+40*len(sections),FA)
pos=header_size
for s in sections:
 s['rawsize']=align(len(s['raw']),FA);s['pos']=pos if s['rawsize'] else 0;pos+=s['rawsize']
 text=next(t for t in sections if t['name']=='.text')
image_size=align(max(s['rva']+s['size'] for s in sections),SA)
init_size=sum(s['rawsize'] for s in sections if s['name'] not in ('.text','.bss'))
bss_size=sum(align(s['size'],FA) for s in sections if s['name']=='.bss')
entry=symbols['mainCRTStartup']-BASE
opt=p('HBBIIIIIQIIHHHHHHIIIIHHQQQQII',0x20b,2,44,text['rawsize'],init_size,bss_size,entry,text['rva'],BASE,SA,FA,6,0,2,1,6,0,0,image_size,header_size,0,2,0x8160,0x100000,0x10000,0x100000,0x1000,0,16)
assert len(opt)==112
dirs=[(0,0)]*16
dirs[1]=(import_rva,import_size);dirs[2]=(resource_rva,len(rb));dirs[5]=(reloc_rva,len(reloc));dirs[12]=(iat_rva,iat_size)
opt+=b''.join(p('II',*d) for d in dirs);assert len(opt)==240
headers=bytes(DOS)+b'PE\0\0'+p('HHIIIHH',0x8664,len(sections),int(now.timestamp()),0,0,240,0x22)+opt
for s in sections:
 headers+=p('8sIIIIIIHHI',s['name'].encode(),s['size'],s['rva'],s['rawsize'],s['pos'],0,0,0,0,chars[s['name']])
out=pad(headers,FA)+b''.join(pad(s['raw'],FA) for s in sections)
assert len(out)==pos
OUT.write_bytes(out)
print(json.dumps(info,ensure_ascii=False));print(OUT, len(out),'bytes, SHA256',hashlib.sha256(out).hexdigest())
