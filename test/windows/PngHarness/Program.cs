using ROSurvivors.Windows;
using System.Diagnostics;
var pixels=File.ReadAllBytes(args[2]);
var timer=Stopwatch.StartNew();
var png=FastPng.Encode(pixels,int.Parse(args[0]),int.Parse(args[1]));
var elapsed=timer.Elapsed.TotalMilliseconds;
File.WriteAllBytes(args[3],png);
Console.WriteLine($"{elapsed:F2}");
