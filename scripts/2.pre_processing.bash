#!/bin/bash 

#-----------------------------------------------------------------------------#
# !SCRIPT: pre_processing
#
# !DESCRIPTION:
#     Script to prepare boundary and initials conditions for MONAN model.
#     
#     Performs the following tasks:
# 
#        o Creates topography, land use and static variables
#        o Ungrib GFS data
#        o Interpolates to model the grid
#        o Creates initial and boundary conditions
#        o Creates scripts to run the model and post-processing (CR: to be modified to phase 3 and 4)
#        o Integrates the MONAN model ((CR: to be modified to phase 3)
#        o Post-processing (netcdf for grib2, latlon regrid, crop) (CR: to be modified to phase 4)
#
#-----------------------------------------------------------------------------#


# Usage instructions: -------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
if [ $# -ne 4 -a $# -ne 1 ]
then
   echo ""
   echo "Instructions: execute the command below"
   echo ""
   echo "${0} EXP_NAME/OP RESOLUTION LABELI FCST"
   echo ""
   echo "EXP_NAME    :: Forcing: GFS"
   echo "            :: Others options to be added later..."
   echo "RESOLUTION  :: number of points in resolution model grid, e.g: 1024002  (24 km)"
   echo "                                                                 40962  (120 km)"
   echo "LABELI      :: Initial date YYYYMMDDHH, e.g.: 2024010100"
   echo "FCST        :: Forecast hours, e.g.: 24 or 36, etc."
   echo ""
   echo "24 hour forecast example for 24km:"
   echo "${0} GFS 1024002 2024010100 24"
   echo "48 hour forecast example for 120km:"
   echo "${0} GFS   40962 2024010100 48"
   echo ""

   exit
fi
#----------------------------------------------------------------------------------------------------


# Load the MONAN environment configuration: ---------------------------------------------------------
#----------------------------------------------------------------------------------------------------
echo ""
echo -e "\033[1;32m==>\033[0m Moduling environment for MONAN model...\n"
. setenv.bash
#----------------------------------------------------------------------------------------------------


# Input variables: ----------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
EXP=${1};         #EXP=GFS
RES=${2};         #RES=1024002
YYYYMMDDHHi=${3}; #YYYYMMDDHHi=2024012000
FCST=${4};        #FCST=24
#----------------------------------------------------------------------------------------------------


# Local variables: ----------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
# Calculating CIs and final forecast dates in model namelist format:
yyyymmddi=${YYYYMMDDHHi:0:8}
hhi=${YYYYMMDDHHi:8:2}
yyyymmddhhf=$(date +"%Y%m%d%H" -d "${yyyymmddi} ${hhi}:00 ${FCST} hours" )
final_date=${yyyymmddhhf:0:4}-${yyyymmddhhf:4:2}-${yyyymmddhhf:6:2}_${yyyymmddhhf:8:2}.00.00
export DIRRUN=${DIRHOMED}/run.${YYYYMMDDHHi}; rm -fr ${DIRRUN}; mkdir -p ${DIRRUN}
#----------------------------------------------------------------------------------------------------


echo -e  "${GREEN}==>${NC} scripts_container last commit: \n"
#git log -1 --name-only
git log | head -1


# Prepare datain/{fixed,WPS_GEOG}: ------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
if [[ ! -d "${DATAIN}/fixed" || ! -d "${DATAIN}/WPS_GEOG" ]]; then
   echo -e "${GREEN}==>${NC} copying and linking fixed input data... \n"
   mkdir -p "${DATAIN}"
   source "${STOOLS}/2datain"
else
   echo -e "${GREEN}==>${NC} datain/{fixed,WPS_GEOG} already exist. Skipping preparation.\n"
fi
#----------------------------------------------------------------------------------------------------


# Building MP_THOMPSON DBL tables: ------------------------------------------------------------------                                               
#----------------------------------------------------------------------------------------------------
echo ""                                                                         
echo -e  "${GREEN}==>${NC} Building MP_THOMPSON DBL tables ...\n"               
                                                                                
files_needed=("${DATAIN}/fixed/MP_THOMPSON_QRacrQG_DATA.DBL" "${DATAIN}/fixed/MP_THOMPSON_QRacrQS_DATA.DBL" "${DATAIN}/fixed/MP_THOMPSON_freezeH2O_DATA.DBL" "${DATAIN}/fixed/MP_THOMPSON_QIautQS_DATA.DBL")

if [ ! -s ${DATAIN}/fixed/MP_THOMPSON_QRacrQG_DATA.DBL ]  || [ ! -s ${DATAIN}/fixed/MP_THOMPSON_QRacrQS_DATA.DBL ] || [ ! -s ${DATAIN}/fixed/MP_THOMPSON_freezeH2O_DATA.DBL ] || [ ! -s ${DATAIN}/fixed/MP_THOMPSON_QIautQS_DATA.DBL ]; then
   echo -e  "${GREEN}==>${NC} This calculation can take around 2 minutes on a supercomputer...\n"
                                                                                
   rm -f ${EXECS}/MP_THOMPSON_*_DATA.DBL                                        
   rm -f ${DATAIN}/fixed/MP_THOMPSON_*_DATA.DBL                                 
                                                                                
   cd ${EXECS}                                                                  
   ${EXECS}/build_tables                                                        
                                                                                
   mv ${EXECS}/MP_THOMPSON_QRacrQG_DATA.DBL    ${DATAIN}/fixed                  
   mv ${EXECS}/MP_THOMPSON_QRacrQS_DATA.DBL    ${DATAIN}/fixed                  
   mv ${EXECS}/MP_THOMPSON_freezeH2O_DATA.DBL  ${DATAIN}/fixed                  
   mv ${EXECS}/MP_THOMPSON_QIautQS_DATA.DBL    ${DATAIN}/fixed                  
                                                                                
   chmod 755 ${DATAIN}/fixed/MP_THOMPSON_*_DATA.DBL                             
   chgrp $USER ${DATAIN}/fixed/MP_THOMPSON_*_DATA.DBL                           
                                                                                
   # verify here if the tables were created                                     
   for file in "${files_needed[@]}"                                             
   do                                                                           
     if [ -s "${file}" ] ; then                                                 
       echo ""                                                                  
       echo -e "${GREEN}==>${NC} File ${file} generated sucessfully in ${EXECS} and moved to ${DATAIN}/fixed!"
       echo                                                                     
     else                                                                       
       echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"                      
       echo -e  "${RED}==>${NC} [${0}] An error occurred during MP_THOMPSON build_tables. At least the file ${file} was not generated. \n"
       exit 1                                                                   
     fi                                                                         
   done                                                                         
else                                                                                                                                                                                                                           
   echo -e "${GREEN}==>${NC} MP_THOMPSON DBL tables already exist in ${DATAIN}/fixed!"
fi  
#----------------------------------------------------------------------------------------------------


# Copying NoahmpTable.TBL from source to datain folder: ---------------------------------------------
#----------------------------------------------------------------------------------------------------
echo ""                                                                         
echo -e "${GREEN}==>${NC} Copying NoahmpTable.TBL from source code to datain fixed folder ...\n"
                                                                                
if [ ! -s ${DATAIN}/fixed/NoahmpTable.TBL ]                                     
then                                                                            
   if [ -s ${MONANDIR}/src/core_atmosphere/physics/physics_noahmp/parameters/NoahmpTable.TBL ]; then
      cp -f ${MONANDIR}/src/core_atmosphere/physics/physics_noahmp/parameters/NoahmpTable.TBL ${DATAIN}/fixed
      chmod 755 ${DATAIN}/fixed/NoahmpTable.TBL                                 
   else                                                                         
      echo -e "${RED}==>${NC} File NoahmpTable.TBL not found in ${MONANDIR}. Please run script 1.install_monan.bash first. \n"
      exit 1                                                                    
   fi                                                                           
else                                                                            
   echo -e "${GREEN}==>${NC} File NoahmpTable.TBL already exist in ${DATAIN}/fixed.\n"
fi
#----------------------------------------------------------------------------------------------------


# Check NOAH-MP soil colour data: -------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
#TODO: EGK - Verify if necessary data for NOAH-MP soil colour pre-processing is present in datain folder
echo -e "${GREEN}==>${NC} Verifying if clm_soilcolour_21class_30s exist in datain WPS_GEOG folder for running NOAH-MP model with MONAN soil colour table activated ...\n"

if [ ! -d ${DATAIN}/WPS_GEOG/clm_soilcolour_21class_30s/ ]
then
   mkdir -p ${DATAIN}/WPS_GEOG
   cd ${DATAIN}/WPS_GEOG
   echo -e "${GREEN}==>${NC} downloading clm_soilcolour_21class_30s/ folder...\n"
# needs to download data from MONAN dataserver or some mirror... 
#   rm -f ${DATAIN}/WPS_GEOG/wget-log*
#   wget https://...
#   ln -sf ${DIRDADOS}/MONAN_datain/datain/WPS_GEOG/clm_soilcolour_21class_30s ${DATAIN}/WPS_GEOG
else
   echo -e "${GREEN}==>${NC} Folder clm_soilcolour_21class_30s already exist in ${DATAIN}/WPS_GEOG.\n"
fi

# moving back to scripts folder
cd ${SCRIPTS}
#----------------------------------------------------------------------------------------------------


# Download or generate the static file: -------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
echo ""
echo "********************************************************************************"
echo "*"
echo "* ATTENTION, please:"
echo "*"
echo "********************************************************************************"
echo ""
read -p "Do you want to download the ready-made static file?  ? [Y/n]" confirma
confirma=${confirma:-Y}

if [[ "${confirma}" =~ ^[Yy]$ ]]
then
   echo ""
   echo -e "${GREEN}==>${NC} OK, downloading static file...."
   echo ""
   wget --no-check-certificate -P "${DATAIN}/fixed" "https://dataserver.cptec.inpe.br/dataserver_dimnt/monan/CONTAINER_DATA/x1.${RES}.static.nc"
   echo ""
fi
#----------------------------------------------------------------------------------------------------


# Creating the x1.${RES}.static.nc file once, if does not exist yet: --------------------------------
#----------------------------------------------------------------------------------------------------
if [[ ${EXP} == "GFS" || ${EXP} == "ERA" ]]; then
   if [ ! -s ${DATAIN}/fixed/x1.${RES}.static.nc ]
   then
      echo -e "${GREEN}==>${NC} Creating static.bash for submiting init_atmosphere to create x1.${RES}.static.nc...\n"
      time ./make_static.bash ${EXP} ${RES} ${YYYYMMDDHHi} ${FCST} || exit 1
   else
      echo -e "${GREEN}==>${NC} File x1.${RES}.static.nc already exist in ${DATAIN}/fixed.\n"
   fi
else
   echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"
   echo -e  "${RED}==>${NC} Static phase fails! Please select EXP=GFS or EXP=ERA.\n"
   echo -e  "${RED}==>${NC} Exiting script. \n"
   exit 1
fi
#----------------------------------------------------------------------------------------------------


# Degrib phase: -------------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
if [[ ${EXP} == "GFS" || ${EXP} == "ERA" ]]
then
   echo -e  "${GREEN}==>${NC} Submitting Degrib for GFS data...\n"
   time ./make_degrib.bash ${EXP} ${RES} ${YYYYMMDDHHi} ${FCST} || exit 1
else
   echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"
   echo -e  "${RED}==>${NC} Degrib phase fails! Please select EXP=GFS or EXP=ERA.\n"
   echo -e  "${RED}==>${NC} Exiting script. \n"
   exit 1
fi
#----------------------------------------------------------------------------------------------------


# Init Atmosphere phase: ----------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
if [[ ${EXP} == "GFS" || ${EXP} == "ERA" ]]; then
   echo -e  "\n${GREEN}==>${NC} Submitting Init Atmosphere for real case...\n"
   time ./make_initatmos.bash ${EXP} ${RES} ${YYYYMMDDHHi} ${FCST} || exit 1
else
   echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"
   echo -e  "${RED}==>${NC} Init Atmosphere phase fails! Please select EXP=GFS or EXP=ERA.\n"
   echo -e  "${RED}==>${NC} Exiting script. \n"
   exit 1
fi
#----------------------------------------------------------------------------------------------------


# Init SST phase: -----------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
if [[ ${EXP} == "GFS" || ${EXP} == "ERA" ]]; then
    if [ "$USE_SST_BCS" = true ]; then
        echo -e  "${GREEN}==>${NC} Submitting Sea Surface Temperature (SST) boundary conditions (BCs) script...\n"
        time ./make_sst.bash ${EXP} ${RES} ${YYYYMMDDHHi} ${FCST}
    fi
else
   echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"
   echo -e  "${RED}==>${NC} Init Atmosphere phase fails! Please select EXP=GFS or EXP=ERA.\n"
   echo -e  "${RED}==>${NC} Exiting script. \n"
   exit 1
fi
#----------------------------------------------------------------------------------------------------


# LBCs phase: ---------------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
if [[ $MODERUN == "R" ]]; then
   echo -e  "\n${GREEN}==>${NC} Submitting LBCs (lateral boundary conditions) script...\n"
   time ./make_lbcs.bash ${EXP} ${RES} ${YYYYMMDDHHi} ${FCST} || exit 1
elif [[ $MODERUN == "G" ]]; then
   : # it does not need the LBC (lateral boundary conditions)
else
   echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"
   echo -e  "${RED}==>${NC} LBCs phase fails! Please select MODERUN=R or G.\n"
   echo -e  "${RED}==>${NC} Exiting script. \n"
   exit 1
fi
#----------------------------------------------------------------------------------------------------


echo -e "\n$(basename "$0") completed successfully.\n"

