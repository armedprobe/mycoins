program mycoins;

{$mode objfpc}{$H+}{$codepage utf8}

uses
  SysUtils, Interfaces, Forms, UIMain;

{$R *.res}

function GetDbOption: string;
var
  I: Integer;
  Arg: string;
begin
  Result := '';
  for I := 1 to ParamCount do
  begin
    Arg := ParamStr(I);
    if Copy(Arg, 1, 5) = '--db=' then
    begin
      Result := Copy(Arg, 6, MaxInt);
      Exit;
    end;
    if (Arg = '--db') and (I < ParamCount)
      and (Copy(ParamStr(I + 1), 1, 2) <> '--') then
    begin
      Result := ParamStr(I + 1);
      Exit;
    end;
  end;
end;

begin
  DefaultSystemCodePage := CP_UTF8;
  DefaultFormatSettings.ThousandSeparator := ' ';
  DefaultFormatSettings.DecimalSeparator := '.';
  DefaultFormatSettings.ShortDateFormat := 'yyyy-mm-dd';
  DefaultFormatSettings.DateSeparator := '-';

  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.CreateForm(TFormMain, FormMain);
  if FormMain.Boot(GetDbOption) then
    Application.Run
  else
    FormMain.Free;
end.
