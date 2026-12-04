@echo off
setlocal
if not defined XILINX_VIVADO (
    echo Run this script from a Vivado command prompt.
    exit /b 1
)
pushd "%~dp0.."
if not exist build\xsim mkdir build\xsim
pushd build\xsim
if exist xsim.dir\pulse_generator_io_sim rmdir /s /q xsim.dir\pulse_generator_io_sim
if exist xsim.log del /q xsim.log

call xvlog -sv ..\..\rtl\pulse_delay_loader.sv ..\..\rtl\pulse_scheduler.sv ..\..\rtl\pulse_generator_top.v ..\..\sim\pulse_generator_io_tb.sv
if errorlevel 1 goto failed
call xvlog "%XILINX_VIVADO%\data\verilog\src\glbl.v"
if errorlevel 1 goto failed
call xelab -L unisims_ver -L secureip -L xpm -s pulse_generator_io_sim work.pulse_generator_io_tb work.glbl
if errorlevel 1 goto failed
call xsim pulse_generator_io_sim -runall
if errorlevel 1 goto failed
findstr /C:"PASS pulse_generator_io_tb" xsim.log >nul
if errorlevel 1 goto failed
popd
popd
exit /b 0

:failed
popd
popd
exit /b 1
