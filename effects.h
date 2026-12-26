// Composite only pixels inside the current crop. Never sample adjacent windows.
void filterMark(Graphics& g,int x,int y,int w,int h,bool blur){
    RECT region=box(x,y,w,h),clip;
    if(!IntersectRect(&clip,&region,&sel.r))return;
    int step=std::max(4,px(blur?8:14));
    int cols=(width(clip)+step-1)/step,rows=(height(clip)+step-1)/step;
    Bitmap mosaic(cols,rows,PixelFormat32bppRGB);
    {
        Graphics down(&mosaic);
        Bitmap src(desktop.w,desktop.h,desktop.w*4,PixelFormat32bppRGB,desktop.pixels);
        down.SetInterpolationMode(InterpolationModeHighQualityBilinear);
        auto part=std::unique_ptr<Bitmap>(src.Clone(int(clip.left),int(clip.top),width(clip),height(clip),PixelFormat32bppRGB));
        if(!part || part->GetLastStatus()!=Ok)throw E_OUTOFMEMORY;
        down.DrawImage(part.get(),0,0,cols,rows);
    }
    auto state=g.Save();
    g.SetInterpolationMode(blur?InterpolationModeHighQualityBicubic:InterpolationModeNearestNeighbor);
    g.SetPixelOffsetMode(PixelOffsetModeHalf);
    ImageAttributes edges;edges.SetWrapMode(WrapModeTileFlipXY);
    g.DrawImage(&mosaic,Rect(clip.left,clip.top,width(clip),height(clip)),0,0,cols,rows,UnitPixel,&edges);
    g.Restore(state);
}


