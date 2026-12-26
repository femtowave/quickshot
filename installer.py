"""Build the embedded per-user MSI and the multilingual QuickShotSetup.exe."""
import ctypes as C
from ctypes import wintypes as W
from pathlib import Path
import os, subprocess, uuid

os.chdir(Path(__file__).resolve().parent / "build")
dll = C.WinDLL("msi")
u, p, s = W.UINT, C.c_void_p, C.c_wchar_p

def call(name, types, *args):
    f = getattr(dll, "Msi" + name)
    f.argtypes = types
    f.restype = u
    r = f(*args)
    if r:
        raise RuntimeError(name, r, args)

def close(h):
    call("CloseHandle", [u], h)

def sql(stmt, record=0):
    v = u()
    call("DatabaseOpenViewW", [u,s,p], db, stmt, C.byref(v))
    call("ViewExecute", [u,u], v, record)
    call("ViewClose", [u], v)
    close(v)

def table(name, spec, rows):
    cols = []
    for pair in spec.split(","):
        col, typ = pair.split(" ", 1)
        cols.append(col)
    definition = ", ".join("`" + a + "` " + b for a,b in (q.split(" ",1) for q in spec.split(",")))
    sql(f"CREATE TABLE `{name}` ({definition} PRIMARY KEY `{cols[0]}`)")
    for row in rows:
        pairs = [(c,v) for c,v in zip(cols,row) if v is not None]
        fields = ",".join(f"`{c}`" for c,v in pairs)
        values = ",".join(str(v) if isinstance(v,int) else f"'{v}'" for c,v in pairs)
        sql(f"INSERT INTO `{name}` ({fields}) VALUES ({values})")

def guid():
    return "{" + str(uuid.uuid4()).upper() + "}"

exe = Path("QuickShot.exe")
msi = Path("QuickShotSetup.msi")
cab = Path("media.cab")
subprocess.run(["makecab", "/D", "CompressionType=MSZIP", str(exe), str(cab)],check=True)
db = u()
call("OpenDatabaseW", [s,p,p], str(msi), 3, C.byref(db))
summary=u()
call("GetSummaryInformationW", [u,s,u,p], db,None,12,C.byref(summary))
for prop, val in [(2,"Installation Database"),(3,"QuickShot"),(4,"QuickShot"),(7,"x64;1033"),
                  (9,guid()),(14,500),(15,10),(18,"QuickShot build")]:
    integer=isinstance(val,int)
    call("SummaryInfoSetPropertyW",[u,u,u,C.c_int,p,s],summary,prop,3 if integer else 30,
         val if integer else 0,None,None if integer else val)
call("SummaryInfoPersist",[u],summary)
close(summary)
table("Property","Property CHAR(72) NOT NULL,Value CHAR(0) NOT NULL",[
    ("ProductName","QuickShot"),("Manufacturer","QuickShot"),("ProductLanguage","1033"),
    ("ProductVersion","2.2.0"),("ProductCode","{5240297D-F359-4A00-BF46-D70A4A9A17E8}"),
    ("UpgradeCode","{280EB1AA-86F9-47CC-BED3-E2E7E10837EF}"),("INSTALLLEVEL","1"),
    ("SecureCustomProperties","PREVIOUS;NEWER"),
    ("ARPNOMODIFY","1"),("ARPCOMMENTS","Alt + S screen capture and recording")])
# Upgrade only prior per-user QuickShot releases, within the install transaction.
sql("CREATE TABLE `Upgrade` (`UpgradeCode` CHAR(38) NOT NULL, `VersionMin` CHAR(20), `VersionMax` CHAR(20), `Language` CHAR(255), `Attributes` LONG NOT NULL, `Remove` CHAR(255), `ActionProperty` CHAR(72) NOT NULL PRIMARY KEY `UpgradeCode`, `VersionMin`, `VersionMax`, `Language`, `Attributes`)")
upgrade="{280EB1AA-86F9-47CC-BED3-E2E7E10837EF}"
sql(f"INSERT INTO `Upgrade` (`UpgradeCode`,`VersionMax`,`Attributes`,`ActionProperty`) VALUES ('{upgrade}','2.2.0',0,'PREVIOUS')")
sql(f"INSERT INTO `Upgrade` (`UpgradeCode`,`VersionMin`,`Attributes`,`ActionProperty`) VALUES ('{upgrade}','2.2.0',2,'NEWER')")
table("LaunchCondition","Condition CHAR(255) NOT NULL,Description CHAR(255) NOT NULL LOCALIZABLE",
      [("Installed OR NOT NEWER","A newer version of QuickShot is installed.")])
table("Directory","Directory CHAR(72) NOT NULL,Directory_Parent CHAR(72),DefaultDir CHAR(255) NOT NULL LOCALIZABLE",[
    ("TARGETDIR",None,"SourceDir"),("LocalAppDataFolder","TARGETDIR","."),
    ("INSTALLDIR","LocalAppDataFolder","QSHOT|QuickShot"),
    ("ProgramMenuFolder","TARGETDIR","."),("StartupFolder","TARGETDIR",".")])
table("Feature","Feature CHAR(38) NOT NULL,Feature_Parent CHAR(38),Title CHAR(64) LOCALIZABLE,Description CHAR(255) LOCALIZABLE,Display SHORT,Level SHORT NOT NULL,Directory_ CHAR(72),Attributes SHORT NOT NULL",
      [("Main",None,"QuickShot",None,1,1,"INSTALLDIR",0)])
table("Component","Component CHAR(72) NOT NULL,ComponentId CHAR(38),Directory_ CHAR(72) NOT NULL,Attributes SHORT NOT NULL,Condition CHAR(255),KeyPath CHAR(72)",
      [("App","{859511B6-A1F4-48DE-AFC8-FC5571EB2712}","INSTALLDIR",260,None,"Installed")])
sql("CREATE TABLE `FeatureComponents` (`Feature_` CHAR(38) NOT NULL, `Component_` CHAR(72) NOT NULL PRIMARY KEY `Feature_`, `Component_`)")
sql("INSERT INTO `FeatureComponents` (`Feature_`,`Component_`) VALUES ('Main','App')")
table("Registry","Registry CHAR(72) NOT NULL,Root SHORT NOT NULL,Key CHAR(255) NOT NULL LOCALIZABLE,Name CHAR(255) LOCALIZABLE,Value CHAR(0) LOCALIZABLE,Component_ CHAR(72) NOT NULL",
      [("Installed",1,r"Software\QuickShot","Location","[INSTALLDIR]","App")])
table("File","File CHAR(72) NOT NULL,Component_ CHAR(72) NOT NULL,FileName CHAR(255) NOT NULL LOCALIZABLE,FileSize LONG NOT NULL,Version CHAR(72),Language CHAR(20),Attributes SHORT,Sequence SHORT NOT NULL",
      [("QuickShot.exe","App","QSHOT.EXE|QuickShot.exe",exe.stat().st_size,"2.2.0.0","1033",512,1)])
table("Media","DiskId SHORT NOT NULL,LastSequence LONG NOT NULL,DiskPrompt CHAR(64) LOCALIZABLE,Cabinet CHAR(255),VolumeLabel CHAR(32),Source CHAR(72)",
      [(1,1,None,"#media.cab")])
table("Shortcut","Shortcut CHAR(72) NOT NULL,Directory_ CHAR(72) NOT NULL,Name CHAR(128) NOT NULL LOCALIZABLE,Component_ CHAR(72) NOT NULL,Target CHAR(72) NOT NULL,Arguments CHAR(255),Description CHAR(255) LOCALIZABLE,Hotkey SHORT,Icon_ CHAR(72),IconIndex SHORT,ShowCmd SHORT,WkDir CHAR(72)",
      [(n,d,"QSHOT|QuickShot","App","[#QuickShot.exe]",a,"QuickShot - Alt + S",None,None,None,1,"INSTALLDIR")
       for n,d,a in [("Launch","ProgramMenuFolder",None),("OnLogin","StartupFolder","/startup")]])
table("CustomAction","Action CHAR(72) NOT NULL,Type SHORT NOT NULL,Source CHAR(72),Target CHAR(255)",
      [("StartQuickShot",210,"QuickShot.exe",None)])
common=[("FindRelatedProducts",None,25),("LaunchConditions",None,100),("CostInitialize",None,800),("FileCost",None,900),("CostFinalize",None,1000)]
seq="Action CHAR(72) NOT NULL,Condition CHAR(255),Sequence SHORT"
table("InstallUISequence",seq,common+[("ExecuteAction",None,1300)])
table("InstallExecuteSequence",seq,common+[
    ("InstallValidate",None,1400),("InstallInitialize",None,1500),("RemoveExistingProducts","PREVIOUS",1510),("ProcessComponents",None,1600),
    ("UnpublishFeatures",None,1800),("RemoveRegistryValues",None,2600),("RemoveShortcuts",None,3200),
    ("RemoveFiles",None,3500),("RemoveFolders",None,3600),("InstallFiles",None,4000),
    ("CreateShortcuts",None,4500),("WriteRegistryValues",None,5000),("RegisterUser",None,6000),
    ("RegisterProduct",None,6100),("PublishFeatures",None,6300),("PublishProduct",None,6400),
    ("InstallFinalize",None,6600),("StartQuickShot","NOT Installed AND UILevel >= 4 AND NOT REMOVE",6700)])
record=dll.MsiCreateRecord(2)
call("RecordSetStringW",[u,u,s],record,1,cab.name)
call("RecordSetStreamW",[u,u,s],record,2,str(cab.resolve()))
sql("INSERT INTO `_Streams` (`Name`,`Data`) VALUES (?,?)",record)
close(record)
call("DatabaseCommit",[u],db)
close(db)
print(msi.resolve(),msi.stat().st_size)
# The Windows SDK tools are supplied by the x64 developer command prompt.
version = Path("../app.rc").read_text(encoding="utf-8")
Path("version.rc").write_text(version.replace("QuickShot.exe","QuickShotSetup.exe"),encoding="utf-8")
subprocess.run(["rc","/nologo","/i",".","/fo","setup.res","../setup.rc"],check=True)
subprocess.run(["cl","/nologo","/std:c++17","/EHsc","/utf-8","/O2","/MT","/W4",
                "../setup.cpp","setup.res","gdi32.lib","gdiplus.lib","shlwapi.lib","user32.lib","advapi32.lib","shell32.lib",
                "msi.lib","ole32.lib","uuid.lib","/Fe:QuickShotSetup.exe","/link","/SUBSYSTEM:WINDOWS",
                "/MANIFEST:EMBED","/MANIFESTINPUT:../app.manifest"],check=True)
print(Path("QuickShotSetup.exe").resolve())
