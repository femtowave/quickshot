// Record the real screen through the app's own window procedure.
// Needs an interactive desktop. Exits with 1 if any check fails.
#define QUICKSHOT_TEST
#define NOMINMAX
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <cstdio>
#include <powrprof.h>
#include <imm.h>
#include <psapi.h>
#pragma comment(lib,"powrprof.lib")
#pragma comment(lib,"imm32.lib")
#pragma comment(lib,"psapi.lib")
static int warnings=0;
#define MessageBoxW(w,text,...) (++warnings,wprintf(L"warning: %ls\n",text),IDOK)
#include "main.cpp"

static int failures=0;
void expect(bool ok,const char* what){
    printf("%s %s\n",ok?"PASS":"FAIL",what);fflush(stdout);
    if(!ok)++failures;
}
void pump(int ms,bool untilReady=false){
    auto end=GetTickCount64()+ms;
    do{
        MSG m;while(PeekMessageW(&m,nullptr,0,0,PM_REMOVE)){TranslateMessage(&m);DispatchMessageW(&m);}
        if(untilReady && mode==Ready)return;
        Sleep(5);
    }while(GetTickCount64()<end);
}
bool awake(){
    ULONG state=0;
    CallNtPowerInformation(SystemExecutionState,nullptr,0,&state,sizeof(state));
    return (state&ES_DISPLAY_REQUIRED) && (state&ES_SYSTEM_REQUIRED);
}
void startRecording(){
    begin();
    sel.r=box(40,40,640,360);
    record();
    for(int i=0;i<1000 && mode==Record && !rec.ready;i++)pump(10);
}
double seconds(const wstring& file){
    ComPtr<IMFSourceReader> reader;PROPVARIANT v;PropVariantInit(&v);
    if(FAILED(MFCreateSourceReaderFromURL(file.c_str(),nullptr,&reader)))return -1;
    if(FAILED(reader->GetPresentationAttribute((DWORD)MF_SOURCE_READER_MEDIASOURCE,MF_PD_DURATION,&v)))return -1;
    return v.uhVal.QuadPart/1e7;
}
int main(){
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    GdiplusStartupInput input;ULONG_PTR token;GdiplusStartup(&token,&input,nullptr);
    MFStartup(MF_VERSION);
    captureDirectory=(fs::current_path()/L"recordings").wstring();
    fs::remove_all(captureDirectory);fs::create_directory(captureDirectory);
    WNDCLASSW wc={};wc.lpfnWndProc=procedure;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=ClassName;
    RegisterClassW(&wc);
    wnd=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_TOPMOST,ClassName,L"QuickShot",WS_POPUP,0,0,1,1,nullptr,nullptr,wc.hInstance,nullptr);
    if(!wnd)return 1;

    startRecording();
    auto begun=GetTickCount64();
    auto memory=[]{PROCESS_MEMORY_COUNTERS m={sizeof(m)};GetProcessMemoryInfo(GetCurrentProcess(),&m,sizeof(m));return m.PagefileUsage>>20;};
    pump(60000,true);auto first=memory();
    pump(1740000,true);auto last=memory();
    printf("Ran %llu s, memory %llu to %llu MB, %u skipped\n",(GetTickCount64()-begun)/1000,(unsigned long long)first,(unsigned long long)last,rec.dropped.load());
    expect(mode==Record,"The recording runs until it is stopped");
    stop();pump(20000,true);
    double length=seconds(rec.result);printf("%.1f seconds saved\n",length);
    expect(length>1795 && warnings==0,"The long recording is saved");
    expect(last<first+30,"Memory stays level");
    return failures!=0;
}
