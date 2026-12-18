/* LuVideo Studio portable launcher. Uses Win32 API only, no C runtime.
 * Extracts embedded application into a unique temporary directory,
 * starts the installed PowerShell 7 runtime, then removes its payload.
 * Windows x64 ABI. No network, no elevation, no installer. */
#include <stdint.h>
#include <stddef.h>
typedef uint32_t DWORD;
typedef int32_t BOOL;
typedef void *HANDLE;
typedef wchar_t W;
typedef const W *LPCWSTR;
typedef W *LPWSTR;
typedef struct {
 DWORD cb; LPWSTR lpReserved,lpDesktop,lpTitle;
 DWORD dwX,dwY,dwXSize,dwYSize,dwXCountChars,dwYCountChars,dwFillAttribute,dwFlags;
 uint16_t wShowWindow,cbReserved2; unsigned char *lpReserved2;
 HANDLE hStdInput,hStdOutput,hStdError;
} STARTUPINFOW;
typedef struct { HANDLE hProcess,hThread; DWORD dwProcessId,dwThreadId; } PROCESS_INFORMATION;
#define API(ret,name,args) extern ret (*iat_##name) args
API(DWORD,GetTempPathW,(DWORD,LPWSTR));
API(unsigned int,GetTempFileNameW,(LPCWSTR,LPCWSTR,unsigned int,LPWSTR));
API(BOOL,DeleteFileW,(LPCWSTR));
API(BOOL,CreateDirectoryW,(LPCWSTR,void*));
API(BOOL,RemoveDirectoryW,(LPCWSTR));
API(HANDLE,CreateFileW,(LPCWSTR,DWORD,DWORD,void*,DWORD,DWORD,HANDLE));
API(BOOL,WriteFile,(HANDLE,const void*,DWORD,DWORD*,void*));
API(BOOL,CloseHandle,(HANDLE));
API(DWORD,GetEnvironmentVariableW,(LPCWSTR,LPWSTR,DWORD));
API(DWORD,GetFileAttributesW,(LPCWSTR));
API(DWORD,SearchPathW,(LPCWSTR,LPCWSTR,LPCWSTR,DWORD,LPWSTR,LPWSTR*));
API(BOOL,CreateProcessW,(LPCWSTR,LPWSTR,void*,void*,BOOL,DWORD,void*,LPCWSTR,STARTUPINFOW*,PROCESS_INFORMATION*));
API(DWORD,WaitForSingleObject,(HANDLE,DWORD));
API(BOOL,GetExitCodeProcess,(HANDLE,DWORD*));
API(void,ExitProcess,(DWORD));
API(int,MessageBoxW,(void*,LPCWSTR,LPCWSTR,unsigned int));
API(LPWSTR,GetCommandLineW,(void));
API(DWORD,GetModuleFileNameW,(HANDLE,LPWSTR,DWORD));
API(DWORD,GetCurrentProcessId,(void));
API(BOOL,SetEnvironmentVariableW,(LPCWSTR,LPCWSTR));
#define CAP 32768u
static W temp[CAP],dir[CAP],path[CAP],pwsh[CAP],cmd[CAP],envpath[CAP],appPath[CAP],pidText[24];
static STARTUPINFOW si;
static PROCESS_INFORMATION pi;
static unsigned int extracted;
static int hasdir;
#define ASSET(n) extern const unsigned char asset_##n[],asset_##n##_end[]
ASSET(app);ASSET(main);ASSET(folder);ASSET(about);ASSET(icon);ASSET(png);ASSET(info);ASSET(demo);ASSET(boot);ASSET(updates);ASSET(updateui);ASSET(updatehelper);
static size_t length(const W *s){size_t n=0;while(s[n])n++;return n;}
static int copy(W *out,const W *in){size_t n=length(in);if(n>=CAP)return 0;for(size_t i=0;i<=n;i++)out[i]=in[i];return 1;}
static int append(W *out,const W *in){size_t a=length(out),b=length(in);if(a+b>=CAP)return 0;for(size_t i=0;i<=b;i++)out[a+i]=in[i];return 1;}
static const W *asset_name(unsigned int i){
 switch(i){
 case 0:return L"LuVideoStudio.ps1";
 case 1:return L"MainWindow.xaml";
 case 2:return L"FolderPicker.xaml";
 case 3:return L"About.xaml";
 case 4:return L"AppIcon.ico";
 case 5:return L"AppIcon.png";
 case 6:return L"BuildInfo.json";
 case 7:return L"Demo.json";
 case 8:return L"Bootstrap.ps1";
 case 9:return L"Updates.ps1";
 case 10:return L"UpdateCenter.xaml";
 case 11:return L"UpdateHelper.ps1";
 default:return L"";
 }
}
static const unsigned char *asset_data(unsigned int i,DWORD *size){
 const unsigned char *a=0,*b=0;
 switch(i){
 case 0:a=asset_app;b=asset_app_end;break;
 case 1:a=asset_main;b=asset_main_end;break;
 case 2:a=asset_folder;b=asset_folder_end;break;
 case 3:a=asset_about;b=asset_about_end;break;
 case 4:a=asset_icon;b=asset_icon_end;break;
 case 5:a=asset_png;b=asset_png_end;break;
 case 6:a=asset_info;b=asset_info_end;break;
 case 7:a=asset_demo;b=asset_demo_end;break;
 case 8:a=asset_boot;b=asset_boot_end;break;
 case 9:a=asset_updates;b=asset_updates_end;break;
 case 10:a=asset_updateui;b=asset_updateui_end;break;
 case 11:a=asset_updatehelper;b=asset_updatehelper_end;break;
 }
 *size=(DWORD)(b-a);return a;
}
static int childpath(const W *name){return copy(path,dir)&&append(path,L"\\")&&append(path,name);}
static void cleanup(void){
 if(!hasdir)return;
 for(unsigned int i=0;i<extracted;i++)if(childpath(asset_name(i)))iat_DeleteFileW(path);
 iat_RemoveDirectoryW(dir);
}
static void fail(const W *text){
 cleanup();
 iat_MessageBoxW(0,text,L"LuVideo Studio",0x10);
 iat_ExitProcess(1);
}
static int exists(const W *name){DWORD a=iat_GetFileAttributesW(name);return a!=0xffffffffu && !(a&0x10);}
static int tryenv(const W *var){
 DWORD n=iat_GetEnvironmentVariableW(var,pwsh,CAP);
 if(!n||n>=CAP)return 0;
 return append(pwsh,L"\\PowerShell\\7\\pwsh.exe")&&exists(pwsh);
}
static int find_pwsh(void){
 if(tryenv(L"ProgramW6432")||tryenv(L"ProgramFiles"))return 1;
 DWORD n=iat_GetEnvironmentVariableW(L"PATH",envpath,CAP);
 if(n&&n<CAP){DWORD got=iat_SearchPathW(envpath,L"pwsh.exe",0,CAP,pwsh,0);if(got&&got<CAP&&exists(pwsh))return 1;}
 return 0;
}
static int demo_requested(void){
 const W *s=iat_GetCommandLineW();
 /* Only match a trailing standalone --demo or -Demo after the launcher path. */
 size_t n=length(s);
 while(n&&s[n-1]==L' ')n--;
 const W *flag1=L"--demo",*flag2=L"-Demo";
 const W *f=flag1;
 for(int trial=0;trial<2;trial++){
  size_t k=length(f);
  if(n>k&&s[n-k-1]==L' '){
   size_t j=0;while(j<k&&s[n-k+j]==f[j])j++;if(j==k)return 1;
  }
  f=flag2;
 }
 return 0;
}
void mainCRTStartup(void){
 if(!find_pwsh())fail(L"PowerShell 7 (pwsh.exe) was not found. Install PowerShell 7 or add it to PATH.");
 DWORD len=iat_GetTempPathW(CAP,temp);
 if(!len||len>=CAP)fail(L"Cannot find the Windows temporary directory.");
 if(!iat_GetTempFileNameW(temp,L"LVS",0,dir))fail(L"Cannot create a temporary work directory.");
 if(!iat_DeleteFileW(dir)||!iat_CreateDirectoryW(dir,0))fail(L"Cannot prepare a unique temporary work directory.");
 hasdir=1;
 for(unsigned int i=0;i<12;i++){
  DWORD amount=0,written=0;const unsigned char *p=asset_data(i,&amount);
  if(!childpath(asset_name(i)))fail(L"Temporary path is too long.");
  HANDLE file=iat_CreateFileW(path,0x40000000u,0,0,1,0x80,0);
  if(file==(HANDLE)(intptr_t)-1)fail(L"Unable to extract the embedded application.");
  extracted=i+1;
  BOOL ok=iat_WriteFile(file,p,amount,&written,0);
  iat_CloseHandle(file);
  if(!ok||written!=amount)fail(L"Unable to write the embedded application.");
 }
 if(!childpath(L"Bootstrap.ps1"))fail(L"Temporary path is too long.");
 cmd[0]=0;
 if(!append(cmd,L"\"")||!append(cmd,pwsh)||!append(cmd,L"\" -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File \"")||!append(cmd,path)||!append(cmd,L"\""))fail(L"PowerShell command line is too long.");
 if(demo_requested()&&!append(cmd,L" -Demo"))fail(L"Command line is too long.");
 /* Pass the actual native launcher identity to the child, not its temporary path. */
 DWORD appLen=iat_GetModuleFileNameW(0,appPath,CAP);
 if(!appLen||appLen>=CAP)fail(L"Cannot resolve the portable EXE path.");
 DWORD pid=iat_GetCurrentProcessId(); unsigned int digits=0;
 do{pidText[digits++]=(W)(L'0'+pid%10);pid/=10;}while(pid&&digits<23);
 for(unsigned int i=0;i<digits/2;i++){W c=pidText[i];pidText[i]=pidText[digits-1-i];pidText[digits-1-i]=c;}
 pidText[digits]=0;
 if(!iat_SetEnvironmentVariableW(L"LUVIDEO_APP_EXE",appPath)||!iat_SetEnvironmentVariableW(L"LUVIDEO_LAUNCHER_PID",pidText))fail(L"Cannot set portable launcher identity.");
 si.cb=(DWORD)sizeof(si);
 /* CREATE_NO_WINDOW suppresses the console, not the WPF window. */
 if(!iat_CreateProcessW(pwsh,cmd,0,0,0,0x08000000u,0,dir,&si,&pi))fail(L"Could not start PowerShell 7. Check Windows security policy and the installed runtime.");
 iat_CloseHandle(pi.hThread);
 iat_WaitForSingleObject(pi.hProcess,0xffffffffu);
 DWORD status=1;
 iat_GetExitCodeProcess(pi.hProcess,&status);
 iat_CloseHandle(pi.hProcess);
 cleanup();
 if(status)iat_MessageBoxW(0,L"LuVideo Studio closed with an error. See %LOCALAPPDATA%\\LuVideoStudio\\startup-error.log if available.",L"LuVideo Studio",0x30);
 iat_ExitProcess(status);
}
