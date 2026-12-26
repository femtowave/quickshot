// Included inside the application namespace.
using Shot=std::shared_ptr<Surface>;
const wchar_t* tr(const wchar_t* en,const wchar_t* tw,const wchar_t* cn){
    return ui::Phrase(en,tw,cn)();
}
RECT lastArea{};
wstring lastFile;
bool delayed=false;
int countdown=0;
ULONGLONG deadline=0;
void remember(){
    lastArea=sel.r;
    OffsetRect(&lastArea,desk.left,desk.top);
}
void recall(){
    RECT r=lastArea;
    OffsetRect(&r,-desk.left,-desk.top);
    if(!IsRectEmpty(&r) && r.left>=0 && r.top>=0 && r.right<=desktop.w && r.bottom<=desktop.h)
        sel.r=r;
    else MessageBeep(MB_ICONINFORMATION);
}
struct Input {
    const wchar_t* title;
    wstring value;
    bool size=false,multi=false;
};
INT_PTR CALLBACK inputProc(HWND h,UINT msg,WPARAM wp,LPARAM lp){
    if(msg==WM_INITDIALOG){
        auto in=(Input*)lp;
        SetWindowLongPtrW(h,DWLP_USER,lp);
        SetWindowTextW(h,in->title);
        auto child=[&](int id,const wchar_t* cls,const wchar_t* name,DWORD flags,int x,int y,int w,int ht){
            RECT r={x,y,x+w,y+ht};MapDialogRect(h,&r);
            auto c=CreateWindowExW(id==10?WS_EX_CLIENTEDGE:0,cls,name,WS_VISIBLE|WS_CHILD|WS_TABSTOP|flags,
                r.left,r.top,width(r),height(r),h,(HMENU)(INT_PTR)id,nullptr,nullptr);
            SendMessageW(c,WM_SETFONT,(WPARAM)GetStockObject(DEFAULT_GUI_FONT),TRUE);
            return c;
        };
        int offset=in->multi?115:0;
        auto edit=child(10,L"EDIT",in->value.c_str(),in->multi?(ES_MULTILINE|ES_WANTRETURN|ES_AUTOVSCROLL|WS_VSCROLL):ES_AUTOHSCROLL,8,8,206,19+offset);
        SendMessageW(edit,EM_LIMITTEXT,in->multi?std::max<size_t>(1000000,in->value.size()+1000):240,0);
        child(IDOK,L"BUTTON",in->multi?ui::snap():tr(L"OK",L"確定",L"确定"),BS_DEFPUSHBUTTON,106,33+offset,52,17);
        child(IDCANCEL,L"BUTTON",tr(L"Cancel",L"取消",L"取消"),0,162,33+offset,52,17);
        SetFocus(edit);SendMessageW(edit,EM_SETSEL,0,-1);
        return FALSE;
    }
    if(msg==WM_COMMAND && LOWORD(wp)==IDOK){
        std::vector<wchar_t> chars(GetWindowTextLengthW(GetDlgItem(h,10))+1);
        auto buf=chars.data();GetDlgItemTextW(h,10,buf,int(chars.size()));
        auto in=(Input*)GetWindowLongPtrW(h,DWLP_USER);
        if(!*buf)return TRUE;
        if(in->size){
            unsigned w=0,hgt=0;wchar_t extra=0;
            if(swscanf_s(buf,L"%6u %*[xX×] %6u %lc",&w,&hgt,&extra,1)!=2 || !w || !hgt || w>unsigned(desktop.w) || hgt>unsigned(desktop.h)){
                MessageBeep(MB_ICONWARNING);return TRUE;
            }
            sel.r=box(fit(sel.r.left,0,desktop.w-w),fit(sel.r.top,0,desktop.h-hgt),w,hgt);
        }
        in->value=buf;EndDialog(h,IDOK);return TRUE;
    }
    if(msg==WM_CLOSE || (msg==WM_COMMAND && LOWORD(wp)==IDCANCEL)){EndDialog(h,IDCANCEL);return TRUE;}
    return FALSE;
}
bool prompt(Input& in){
    struct alignas(4) Template {DLGTEMPLATE d;WORD menu,cls,title;} data{};
    data.d.style=WS_POPUP|WS_CAPTION|WS_SYSMENU|DS_MODALFRAME|DS_CENTER;
    data.d.cx=222;data.d.cy=in.multi?173:58;
    return DialogBoxIndirectParamW(GetModuleHandleW(nullptr),&data.d,wnd,inputProc,(LPARAM)&in)==IDOK;
}
LRESULT CALLBACK pinProc(HWND h,UINT msg,WPARAM wp,LPARAM lp){
    auto img=(Shot*)GetWindowLongPtrW(h,GWLP_USERDATA);
    if(msg==WM_PAINT && img){
        PAINTSTRUCT ps;HDC dc=BeginPaint(h,&ps);
        RECT r;GetClientRect(h,&r);
        SetStretchBltMode(dc,HALFTONE);SetBrushOrgEx(dc,0,0,nullptr);
        StretchBlt(dc,0,0,width(r),height(r),(*img)->dc,0,0,(*img)->w,(*img)->h,SRCCOPY);
        EndPaint(h,&ps);return 0;
    }
    if(msg==WM_LBUTTONDOWN){SendMessageW(h,WM_NCLBUTTONDOWN,HTCAPTION,0);return 0;}
    if(msg==WM_RBUTTONUP || (msg==WM_KEYDOWN && wp==VK_ESCAPE)){DestroyWindow(h);return 0;}
    if(msg==WM_MOUSEWHEEL && img){
        RECT r;GetWindowRect(h,&r);
        double z=std::clamp(width(r)* (GET_WHEEL_DELTA_WPARAM(wp)>0?1.1:1/1.1)/(*img)->w,0.1,4.);
        SetWindowPos(h,nullptr,0,0,std::max(1,int((*img)->w*z)),std::max(1,int((*img)->h*z)),SWP_NOMOVE|SWP_NOZORDER);
        return 0;
    }
    if(msg==WM_NCDESTROY)delete img;
    return DefWindowProcW(h,msg,wp,lp);
}
bool pinShot(Shot image){
    WNDCLASSW wc={};wc.lpfnWndProc=pinProc;wc.hInstance=GetModuleHandleW(nullptr);
    wc.hCursor=LoadCursorW(nullptr,IDC_SIZEALL);wc.lpszClassName=L"QuickShot.Pin";
    RegisterClassW(&wc);
    auto data=std::make_unique<Shot>(image);
    HWND h=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_TOPMOST,wc.lpszClassName,L"QuickShot",WS_POPUP|WS_BORDER,
        desk.left+sel.r.left,desk.top+sel.r.top,image->w+2,image->h+2,nullptr,nullptr,wc.hInstance,nullptr);
    if(!h)return false;
    SetWindowLongPtrW(h,GWLP_USERDATA,(LONG_PTR)data.release());
    ShowWindow(h,SW_SHOWNORMAL);return true;
}
bool copyText(const wstring& text){
    size_t n=(text.size()+1)*sizeof(wchar_t);
    HGLOBAL mem=GlobalAlloc(GMEM_MOVEABLE,n);
    void* dest=mem?GlobalLock(mem):nullptr;
    if(!dest){if(mem)GlobalFree(mem);return false;}
    memcpy(dest,text.c_str(),n);GlobalUnlock(mem);
    bool opened=OpenClipboard(wnd)!=0;
    bool ok=opened && EmptyClipboard() && SetClipboardData(CF_UNICODETEXT,mem);
    if(opened)CloseClipboard();
    if(!ok)GlobalFree(mem);
    return ok;
}
std::thread ocrWorker;
wstring resultText;
bool ocrFailed=false;
constexpr UINT OcrDone=WM_APP+7;
void startOcr(Shot image){
    if(ocrWorker.joinable())return;
    auto tag=ui::tags[ui::current];
    ocrWorker=std::thread([image,tag]{
        try{resultText=recognize(image->pixels,image->w,image->h,tag);ocrFailed=false;}
        catch(...){ocrFailed=true;}
        PostMessageW(wnd,OcrDone,0,0);
    });
    SetCursor(LoadCursorW(nullptr,IDC_WAIT));
}
void finishOcr(){
    if(!ocrWorker.joinable())return;
    ocrWorker.join();
    if(mode!=Select){resultText.clear();return;}
    if(ocrFailed)warn(tr(L"Check Windows OCR languages and selection size.",L"請確認 Windows OCR 語言套件或縮小選區。",L"请检查 Windows OCR 语言包或缩小选区。"));
    else if(resultText.empty())warn(tr(L"No text found.",L"未辨識到文字。",L"未识别到文字。"));
    else{
        Input in{tr(L"OCR · Review text",L"OCR · 確認辨識文字",L"OCR · 确认识别文字"),resultText,false,true};
        if(prompt(in) && mode==Select){
            if(!copyText(in.value))warn(ui::clipboardBusy());
            else {remember();dismiss();notify(tr(L"Text copied",L"已複製文字",L"已复制文字"),ui::pasteHint());}
        }
    }
    resultText.clear();
}

