program mycoins;

{$mode objfpc}{$H+}{$codepage utf8}

uses
  SysUtils, Interfaces, Forms, UIMain;

{$R *.res}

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
  Application.Run;
end.
