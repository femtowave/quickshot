// Included in the app namespace. Output size is scoped to one selection session.
struct PixelSize { int w=0,h=0; };
struct ScreenshotOutput {
    static constexpr int Custom=5;
    static constexpr PixelSize sizes[]={{1280,720},{1920,1080},{2560,1440},{3840,2160}};
    int choice=0;
    bool locked=true;
    PixelSize custom{};

    PixelSize pixels(int width,int height) const {
        if(width<=0 || height<=0 || choice<0 || choice>Custom)return {};
        if(!choice)return {width,height};
        auto target=choice==Custom?custom:sizes[choice-1];
        if(target.w<1 || target.h<1 || target.w>16384 || target.h>16384 || 1LL*target.w*target.h>32000000)return {};
        if(!locked)return target;
        if(choice!=Custom && height>width)std::swap(target.w,target.h);
        double factor=std::min(double(target.w)/width,double(target.h)/height);
        return {std::max(1,int(width*factor+0.5)),std::max(1,int(height*factor+0.5))};
    }

    // Resample the complete, already annotated screenshot, including opaque masks.
    std::shared_ptr<Surface> render(const std::shared_ptr<Surface>& image) const {
        auto target=pixels(image->w,image->h);
        if(!target.w)throw E_INVALIDARG;
        if(target.w==image->w && target.h==image->h)return image;
        auto result=std::make_shared<Surface>();
        result->init(target.w,target.h);
        Bitmap source(image->w,image->h,image->w*4,PixelFormat32bppRGB,image->pixels);
        Graphics g(result->dc);
        ImageAttributes attr;
        if(attr.SetWrapMode(WrapModeTileFlipXY)!=Ok ||
           g.SetInterpolationMode(InterpolationModeHighQualityBicubic)!=Ok ||
           g.SetPixelOffsetMode(PixelOffsetModeHalf)!=Ok ||
           g.DrawImage(&source,Rect(0,0,target.w,target.h),0,0,image->w,image->h,UnitPixel,&attr)!=Ok)throw E_FAIL;
        g.Flush(FlushIntentionSync);
        GdiFlush();
        return result;
    }
};
ScreenshotOutput screenshotOutput;
wstring dimensions(PixelSize size){
    return std::to_wstring(size.w)+L" × "+std::to_wstring(size.h);
}
PixelSize readSize(HWND dlg,int id){
    wchar_t text[64]{},extra=0;
    unsigned w=0,h=0;
    GetDlgItemTextW(dlg,id,text,64);
    if(swscanf_s(text,L"%6u %*[xX×] %6u %lc",&w,&h,&extra,1)!=2 || !w || !h || w>999999 || h>999999)return {};
    return {int(w),int(h)};
}
bool updateSize(HWND dlg,bool apply){
    auto area=readSize(dlg,10);
    ScreenshotOutput output;
    output.choice=int(SendDlgItemMessageW(dlg,11,CB_GETCURSEL,0,0));
    output.custom=readSize(dlg,12);
    output.locked=IsDlgButtonChecked(dlg,13)==BST_CHECKED;
    EnableWindow(GetDlgItem(dlg,12),output.choice==ScreenshotOutput::Custom);
    EnableWindow(GetDlgItem(dlg,13),output.choice!=0);
    bool valid=area.w>0 && area.w<=desktop.w && area.h<=desktop.h;
    auto result=output.pixels(area.w,area.h);
    wstring note;
    if(!valid)note=tr(L"Check selection size",L"請確認框選尺寸",L"请检查选区尺寸");
    else if(!result.w)note=tr(L"Max 16384 px per side · 32 MP",L"每邊上限 16384 px · 3200 萬像素",L"每边上限 16384 px · 3200 万像素");
    else note=L"PNG   ·   "+dimensions(result)+L" px";
    SetDlgItemTextW(dlg,14,note.c_str());
    EnableWindow(GetDlgItem(dlg,IDOK),valid && result.w);
    if(!valid || !result.w)return false;
    if(apply){
        sel.r=box(fit(sel.r.left,0,desktop.w-area.w),fit(sel.r.top,0,desktop.h-area.h),area.w,area.h);
        screenshotOutput=output;
    }
    return true;
}
INT_PTR CALLBACK sizeProc(HWND dlg,UINT msg,WPARAM wp,LPARAM){
    if(msg==WM_INITDIALOG){
        SetWindowTextW(dlg,tr(L"Screenshot size",L"截圖尺寸",L"截图尺寸"));
        auto add=[&](int id,const wchar_t* cls,const wchar_t* text,DWORD style,int x,int y,int w,int h){
            RECT r=box(x,y,w,h);MapDialogRect(dlg,&r);
            auto c=CreateWindowExW(id==10 || id==12?WS_EX_CLIENTEDGE:0,cls,text,WS_VISIBLE|WS_CHILD|style,
                r.left,r.top,width(r),height(r),dlg,(HMENU)(INT_PTR)id,nullptr,nullptr);
            SendMessageW(c,WM_SETFONT,SendMessageW(dlg,WM_GETFONT,0,0),TRUE);
            return c;
        };
        const auto current=dimensions({width(sel.r),height(sel.r)});
        add(-1,L"STATIC",tr(L"Selection (px)",L"框選範圍 (px)",L"选区范围 (px)"),SS_CENTERIMAGE,12,10,82,20);
        auto edit=add(10,L"EDIT",current.c_str(),WS_TABSTOP|ES_AUTOHSCROLL,96,10,148,20);
        add(-1,L"STATIC",tr(L"Output",L"輸出解析度",L"输出分辨率"),SS_CENTERIMAGE,12,38,82,20);
        auto combo=add(11,L"COMBOBOX",L"",WS_TABSTOP|CBS_DROPDOWNLIST|WS_VSCROLL,96,38,148,120);
        const wchar_t* names[]={tr(L"Original",L"原始解析度",L"原始分辨率"),L"720p   ·   1280 × 720",L"1080p   ·   1920 × 1080",
            L"2K   ·   2560 × 1440",L"4K   ·   3840 × 2160",tr(L"Custom",L"自訂",L"自定义")};
        for(auto name:names)SendMessageW(combo,CB_ADDSTRING,0,(LPARAM)name);
        SendMessageW(combo,CB_SETCURSEL,screenshotOutput.choice,0);
        add(-1,L"STATIC",tr(L"Custom (px)",L"自訂尺寸 (px)",L"自定义尺寸 (px)"),SS_CENTERIMAGE,12,64,82,20);
        auto custom=add(12,L"EDIT",screenshotOutput.custom.w?dimensions(screenshotOutput.custom).c_str():current.c_str(),
                        WS_TABSTOP|ES_AUTOHSCROLL,96,64,148,20);
        for(auto field:{edit,custom})SendMessageW(field,EM_LIMITTEXT,40,0);
        add(13,L"BUTTON",tr(L"Lock aspect ratio",L"鎖定長寬比例",L"锁定宽高比"),WS_TABSTOP|BS_AUTOCHECKBOX,96,89,148,17);
        CheckDlgButton(dlg,13,screenshotOutput.locked?BST_CHECKED:BST_UNCHECKED);
        add(14,L"STATIC",L"",SS_CENTERIMAGE,12,110,232,16);
        add(IDOK,L"BUTTON",tr(L"Apply",L"套用",L"应用"),WS_TABSTOP|BS_DEFPUSHBUTTON,120,134,60,21);
        add(IDCANCEL,L"BUTTON",tr(L"Cancel",L"取消",L"取消"),WS_TABSTOP,184,134,60,21);
        updateSize(dlg,false);
        SetFocus(edit);SendMessageW(edit,EM_SETSEL,0,-1);
        return FALSE;
    }
    if(msg==WM_CLOSE || (msg==WM_COMMAND && LOWORD(wp)==IDCANCEL)){EndDialog(dlg,IDCANCEL);return TRUE;}
    if(msg!=WM_COMMAND)return FALSE;
    int id=LOWORD(wp),event=HIWORD(wp);
    if(id==IDOK){
        if(updateSize(dlg,true))EndDialog(dlg,IDOK);
        return TRUE;
    }
    if(((id==10 || id==12) && event==EN_CHANGE) || (id==11 && event==CBN_SELCHANGE) || (id==13 && event==BN_CLICKED)){
        updateSize(dlg,false);return TRUE;
    }
    return FALSE;
}
struct alignas(4) SizeTemplate {
    DLGTEMPLATE d{};
    WORD menu=0,cls=0,title=0,points=10;
    wchar_t face[16]=L"Segoe UI";
    SizeTemplate(){
        d.style=WS_POPUP|WS_CAPTION|WS_SYSMENU|DS_MODALFRAME|DS_CENTER|DS_SETFONT;
        d.cx=256;d.cy=166;
    }
};
void exactSize(){
    SizeTemplate data;
    DialogBoxIndirectParamW(GetModuleHandleW(nullptr),&data.d,wnd,sizeProc,0);
}
