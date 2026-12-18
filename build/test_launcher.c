/* Linux test harness for the portable launcher's embedded-file and Win32-call logic.
 * Does not run actual Windows or PowerShell. All Win32 calls are mocked.
 */
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <setjmp.h>
#include <assert.h>
#define MS __attribute__((ms_abi))
typedef wchar_t W;
typedef uint32_t D;
static jmp_buf done;
static int exit_status=-1,files=0,deleted=0,launched=0,waited=0,removed=0,demo=0,envs=0;
static char name[200];
static const char *expected[]={"LuVideoStudio.ps1","MainWindow.xaml","FolderPicker.xaml","About.xaml","AppIcon.ico","AppIcon.png","BuildInfo.json","Demo.json","Bootstrap.ps1","Updates.ps1","UpdateCenter.xaml","UpdateHelper.ps1"};
static size_t wlen(const W *s){size_t n=0;while(s[n])n++;return n;}
static void assign(W *out,const W *in){size_t i=0;while((out[i]=in[i]))i++;}
static void narrow(char *out,const W *in){size_t i=0;while(in[i]){out[i]=(char)in[i];i++;}out[i]=0;}
MS static D env(const W *key,W *out,D size){(void)key;(void)size;assign(out,L"C:\\Program Files");return wlen(out);}
MS static D attrs(const W *p){char x[512];narrow(x,p);return strstr(x,"PowerShell\\7\\pwsh.exe")?0x80:0xffffffffu;}
MS static D temp(D size,W *out){(void)size;assign(out,L"C:\\Temp\\");return wlen(out);}
MS static unsigned int tempname(const W *a,const W *b,unsigned int c,W *dst){(void)a;(void)b;(void)c;assign(dst,L"C:\\Temp\\LVS123.tmp");return 1;}
MS static int del(const W *file){char x[512];narrow(x,file);if(strstr(x,".tmp\\"))deleted++;return 1;}
MS static int mkdir_mock(const W *d,void *p){(void)d;(void)p;return 1;}
MS static int rmdir_mock(const W *d){(void)d;removed++;return 1;}
MS static void *create(const W *path,D access,D share,void *sa,D disposition,D flags,void *tmpl){
 (void)access;(void)share;(void)sa;(void)flags;(void)tmpl;
 assert(disposition==1);char x[512];narrow(x,path);char *b=strrchr(x,'\\');assert(b);
 strcpy(name,b+1);assert(files<12);assert(strcmp(name,expected[files])==0);return (void*)1;
}
MS static int write_mock(void *h,const void *buf,D size,D *written,void *o){
 (void)h;(void)o;FILE *f=fopen(name,"rb");assert(f);unsigned char *bytes=malloc(size?size:1);assert(bytes);
 assert(fread(bytes,1,size,f)==size);assert(fgetc(f)==EOF);assert(memcmp(bytes,buf,size)==0);
 fclose(f);free(bytes);*written=size;files++;return 1;
}
MS static int close_mock(void *h){(void)h;return 1;}
MS static D search(const W *p,const W *n,const W *e,D size,W *o,W **part){(void)p;(void)n;(void)e;(void)size;(void)o;(void)part;return 0;}
MS static int process(const W *app,W *cmd,void *a,void *b,int inherit,D flags,void *e,const W *cwd,void *si,void *pi){
 (void)a;(void)b;(void)e;(void)cwd;char x[4096],y[512];narrow(x,cmd);narrow(y,app);
 assert(!inherit&&flags==0x08000000);assert(*(D*)si==104);
 assert(strstr(y,"C:\\Program Files\\PowerShell\\7\\pwsh.exe"));assert(strstr(x," -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File \"C:\\Temp\\LVS123.tmp\\Bootstrap.ps1\""));
 assert((strstr(x," -Demo")!=NULL)==demo);((void**)pi)[0]=(void*)2;((void**)pi)[1]=(void*)3;launched++;return 1;
}
MS static D wait_mock(void *h,D timeout){assert(h==(void*)2&&timeout==0xffffffffu);waited++;return 0;}
MS static int exitcode(void *h,D *status){(void)h;*status=0;return 1;}
MS static void exit_mock(D status){exit_status=status;longjmp(done,1);}
MS static int box(void *w,const W *txt,const W *title,unsigned int flags){(void)w;(void)title;(void)flags;char x[1024];narrow(x,txt);fprintf(stderr,"Unexpected message: %s\n",x);return 0;}
MS static W *command(void){return demo?L"\"C:\\Test\\LuVideo.exe\" --demo":L"\"C:\\Test\\LuVideo.exe\"";}
MS static D module_mock(void *h,W *out,D cap){(void)h;(void)cap;assign(out,L"C:\\Test\\LuVideo.exe");return wlen(out);}
MS static D pid_mock(void){return 1234;}
MS static int setenv_mock(const W *key,const W *value){char x[100],y[512];narrow(x,key);narrow(y,value);if(!strcmp(x,"LUVIDEO_APP_EXE"))assert(!strcmp(y,"C:\\Test\\LuVideo.exe"));else if(!strcmp(x,"LUVIDEO_LAUNCHER_PID"))assert(!strcmp(y,"1234"));else assert(0);envs++;return 1;}
#define PTR(name,func) void *iat_##name=(void*)&func
PTR(GetTempPathW,temp);PTR(GetTempFileNameW,tempname);PTR(DeleteFileW,del);PTR(CreateDirectoryW,mkdir_mock);
PTR(RemoveDirectoryW,rmdir_mock);PTR(CreateFileW,create);PTR(WriteFile,write_mock);PTR(CloseHandle,close_mock);
PTR(GetEnvironmentVariableW,env);PTR(GetFileAttributesW,attrs);PTR(SearchPathW,search);PTR(CreateProcessW,process);
PTR(WaitForSingleObject,wait_mock);PTR(GetExitCodeProcess,exitcode);PTR(ExitProcess,exit_mock);PTR(MessageBoxW,box);PTR(GetCommandLineW,command);PTR(GetModuleFileNameW,module_mock);PTR(GetCurrentProcessId,pid_mock);PTR(SetEnvironmentVariableW,setenv_mock);
extern MS void mainCRTStartup(void);
int main(int argc,char **argv){(void)argv;demo=argc>1;if(!setjmp(done))mainCRTStartup();
 assert(exit_status==0&&files==12&&deleted==12&&removed==1&&launched==1&&waited==1&&envs==2);
 printf("PASS: %s launch, exact bytes for twelve embedded assets, command line, cleanup\n",demo?"demo":"normal");return 0;}
