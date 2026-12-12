#define UNICODE
#define _UNICODE
#define NOMINMAX
#include <windows.h>
#include <msi.h>
#include <shellapi.h>
#include <shlobj.h>
#include <string>
#include <filesystem>
#include <cstdio>
#include "language.h"

#pragma comment(linker,"/manifestdependency:\"type='win32' name='Microsoft.Windows.Common-Controls' version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'\"")
namespace fs=std::filesystem;
namespace {
using ui::Phrase;
constexpr Phrase title{L"QuickShot Setup",L"安裝 QuickShot",L"安装 QuickShot"};
constexpr Phrase prompt{L"Choose your language",L"請選擇語言",L"请选择语言"};
constexpr Phrase about{
    L"Install for this Windows account and start QuickShot at sign-in. Press Alt + S to select an area. You can change the language from the tray menu.",
    L"安裝至目前的 Windows 帳戶，登入時自動啟動。按 Alt + S 框選範圍。日後可在系統匣選單切換語言。",
    L"安装到当前 Windows 帐户，登录时自动启动。按 Alt + S 框选区域。以后可在托盘菜单中切换语言。"};
constexpr Phrase install{L"Install",L"安裝",L"安装"};
constexpr Phrase cancel{L"Cancel",L"取消",L"取消"};
constexpr Phrase busy{L"Installing QuickShot…",L"正在安裝 QuickShot…",L"正在安装 QuickShot…"};
constexpr Phrase closeFirst{L"Exit QuickShot from the tray before installing.",L"請先在系統匣結束 QuickShot，再進行安裝。",L"请先在托盘中退出 QuickShot，再进行安装。"};
constexpr Phrase failed{L"Installation failed. Windows error ",L"安裝失敗，Windows 錯誤代碼 ",L"安装失败，Windows 错误代码 "};
constexpr Phrase restart{L"Restart Windows to finish setup.",L"請重新啟動 Windows 以完成安裝。",L"请重启 Windows 以完成安装。"};
constexpr Phrase manual{
    L"QuickShot could not start. Try opening it from Start. If it is missing, uninstall QuickShot in Windows Settings and run setup again.",
    L"無法啟動 QuickShot。請從開始功能表開啟。如果找不到程式，請在 Windows 設定中解除安裝 QuickShot，再執行安裝程式。",
    L"无法启动 QuickShot。请从开始菜单打开。如果找不到程序，请在 Windows 设置中卸载 QuickShot，然后重新运行安装程序。"};
constexpr auto product=L"{9151BDE8-DC3A-4E00-B036-529FC0F286B1}";
bool installing=false;
void selectLanguage(HWND dlg,ui::Language lang){
    ui::current=lang;
    CheckRadioButton(dlg,100,102,100+lang);
    SetWindowTextW(dlg,title());
    SetDlgItemTextW(dlg,52,prompt());
    SetDlgItemTextW(dlg,54,about());
    SetDlgItemTextW(dlg,IDOK,install());
    SetDlgItemTextW(dlg,IDCANCEL,cancel());
}
struct Payload {
    fs::path dir,path;
    ~Payload(){
        std::error_code ec;
        if(!path.empty())fs::remove(path,ec);
        if(!dir.empty())fs::remove(dir,ec);
    }
    UINT extract(){
        auto module=GetModuleHandleW(nullptr);
        auto res=FindResourceW(module,MAKEINTRESOURCEW(10),RT_RCDATA);
        if(!res)return ERROR_RESOURCE_DATA_NOT_FOUND;
        auto data=LockResource(LoadResource(module,res));
        DWORD length=SizeofResource(module,res);
        if(!data || !length)return ERROR_INVALID_DATA;
        GUID guid;wchar_t name[40];
        if(FAILED(CoCreateGuid(&guid)) || !StringFromGUID2(guid,name,40))return ERROR_GEN_FAILURE;
        auto temp=fs::temp_directory_path()/name;
        if(!CreateDirectoryW(temp.c_str(),nullptr))return GetLastError();
        dir=temp;
        path=dir/L"QuickShotSetup.msi";
        HANDLE file=CreateFileW(path.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if(file==INVALID_HANDLE_VALUE)return GetLastError();
        DWORD written=0;
        bool ok=WriteFile(file,data,length,&written,nullptr) && written==length;
        CloseHandle(file);
        return ok?ERROR_SUCCESS:ERROR_WRITE_FAULT;
    }
};
UINT installPackage(){
    // A registered product can be missing its executable. Repair from the embedded MSI.
    const bool repair=MsiQueryProductStateW(product)==INSTALLSTATE_DEFAULT;
    Payload package;
    UINT result=package.extract();
    if(result)return result;
    auto prior=MsiSetInternalUI(INSTALLUILEVEL_NONE,nullptr);
    result=MsiInstallProductW(package.path.c_str(),repair
        ? L"REINSTALL=ALL REINSTALLMODE=vomus REBOOT=ReallySuppress"
        : L"REBOOT=ReallySuppress");
    MsiSetInternalUI(prior,nullptr);
    return result;
}
bool launch(HWND dlg){
    PWSTR local=nullptr;
    if(FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData,0,nullptr,&local)))return false;
    auto path=fs::path(local)/L"QuickShot"/L"QuickShot.exe";
    CoTaskMemFree(local);
    return (INT_PTR)ShellExecuteW(dlg,L"open",path.c_str(),nullptr,nullptr,SW_SHOWNORMAL)>32;
}
INT_PTR CALLBACK dialog(HWND dlg,UINT msg,WPARAM w,LPARAM){
    if(msg==WM_INITDIALOG){
        auto icon=LoadIconW(GetModuleHandleW(nullptr),MAKEINTRESOURCEW(1));
        SendMessageW(dlg,WM_SETICON,ICON_SMALL,(LPARAM)icon);
        selectLanguage(dlg,ui::load());
        SetFocus(GetDlgItem(dlg,100+ui::current));
        return FALSE;
    }
    if(msg==WM_CLOSE || (msg==WM_COMMAND && LOWORD(w)==IDCANCEL)){
        if(!installing)EndDialog(dlg,IDCANCEL);
        return TRUE;
    }
    if(msg!=WM_COMMAND || installing || HIWORD(w)!=BN_CLICKED)return FALSE;
    int id=LOWORD(w);
    if(id>=100 && id<103){selectLanguage(dlg,ui::Language(id-100));return TRUE;}
    if(id!=IDOK)return FALSE;
    HANDLE running=OpenMutexW(SYNCHRONIZE,FALSE,L"Local\\QuickShot.Client.1");
    if(running){
        CloseHandle(running);MessageBoxW(dlg,closeFirst(),title(),MB_ICONINFORMATION);return TRUE;
    }
    installing=true;
    for(int control:{100,101,102,IDOK,IDCANCEL})EnableWindow(GetDlgItem(dlg,control),FALSE);
    SetDlgItemTextW(dlg,54,busy());
    RedrawWindow(dlg,nullptr,nullptr,RDW_UPDATENOW|RDW_ALLCHILDREN|RDW_INVALIDATE);
    UINT result;
    try{result=installPackage();}catch(...){result=ERROR_INSTALL_FAILURE;}
    if(result!=ERROR_SUCCESS && result!=ERROR_SUCCESS_REBOOT_REQUIRED){
        MessageBoxW(dlg,(failed()+std::to_wstring(result)).c_str(),title(),MB_ICONERROR);
        installing=false;
        for(int control:{100,101,102,IDOK,IDCANCEL})EnableWindow(GetDlgItem(dlg,control),TRUE);
        selectLanguage(dlg,ui::current);return TRUE;
    }
    if(!ui::save(ui::current))MessageBoxW(dlg,ui::preferenceError(),title(),MB_ICONWARNING);
    if(result==ERROR_SUCCESS_REBOOT_REQUIRED)MessageBoxW(dlg,restart(),title(),MB_ICONINFORMATION);
    else if(!launch(dlg))MessageBoxW(dlg,manual(),title(),MB_ICONINFORMATION);
    EndDialog(dlg,IDOK);return TRUE;
}
}
int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,LPWSTR,int){
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    auto result=DialogBoxW(instance,MAKEINTRESOURCEW(20),nullptr,dialog);
    CoUninitialize();
    return result==-1?1:0;
}
